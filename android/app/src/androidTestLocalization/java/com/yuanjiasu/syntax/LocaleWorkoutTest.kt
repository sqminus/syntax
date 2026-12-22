package com.yuanjiasu.syntax

import android.app.LocaleManager
import android.os.LocaleList
import android.os.SystemClock
import android.util.Log
import android.view.accessibility.AccessibilityNodeInfo
import androidx.lifecycle.ViewModelProvider
import androidx.test.core.app.ActivityScenario
import androidx.test.filters.SdkSuppress
import androidx.test.platform.app.InstrumentationRegistry
import com.yuanjiasu.syntax.domain.ActiveWorkout
import com.yuanjiasu.syntax.domain.Exercise
import com.yuanjiasu.syntax.domain.SetMode
import com.yuanjiasu.syntax.domain.WeightUnit
import com.yuanjiasu.syntax.domain.label
import com.yuanjiasu.syntax.domain.sessionNote
import com.yuanjiasu.syntax.integrations.RestTimerService
import org.junit.Assert.*
import org.junit.Test
import java.io.File

/** Run only against the opt-in .localetest package on an unlocked API 33+ device. */
@SdkSuppress(minSdkVersion = 33)
class LocaleWorkoutTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext

    @Test fun appLanguageChangesPreserveStagedAndLoggedSets() {
        check(context.packageName == "com.yuanjiasu.syntax.localetest")
        check(AppPreferences(context).load() == AppSettings())
        val manager = context.getSystemService(LocaleManager::class.java)
        val original = manager.applicationLocales
        val vault = File(context.filesDir, "SyntaxVault")
        val drafts = File(context.noBackupFilesDir, "staged-workouts")
        val recovery = File(context.filesDir, "recovery")
        val workouts = File(vault, "workouts")
        // Never overwrite pre-existing data, even in the instrumentation-only sandbox.
        val folders = listOf(drafts, recovery, workouts)
        check(folders.all { it.listFiles().isNullOrEmpty() }) { "Use a clean .localetest installation" }
        try {
            manager.applicationLocales = LocaleList.forLanguageTags("zh-CN,en-US")
            val staged = ActivityScenario.launch(MainActivity::class.java).use { screen ->
                screen.awaitLocale("zh-Hans")
                screen.edit { startEmpty() }
                screen.edit {
                    val bench = simplifiedChinese.index(exercises).search("平板卧推").first()
                    assertEquals("bench-press", bench.catalogId)
                    append(listOf(bench, Exercise("周一卧推", SetMode.Strength, custom = true)))
                }
                screen.edit { rename("周一卧推") }
                screen.edit {
                    val row = requireNotNull(workout).exercises.first().rows.first()
                    changeInput(0, row.id) {
                        it.copy(first = "62.50", second = "8", firstEntered = true, secondEntered = true,
                            note = "底部停一秒", rpe = 8.5)
                    }
                    // This queued edit completes after the asynchronous input checkpoint.
                    sessionNote("今天不加重量") {}
                }
                val before = screen.current()
                assertTrue(before.isStaged)
                assertNull(before.startedAt)
                assertEquals("今天不加重量", before.document.sessionNote)
                assertEquals("62.50", before.exercises.first().rows.first().first)
                assertEquals(listOf("Bench Press", "周一卧推"), before.document.exercises.map { it.name })
                val file = drafts.listFiles()!!.single()
                val bytes = file.readBytes()
                awaitVisible("卧推")
                manager.applicationLocales = LocaleList.forLanguageTags("en-US")
                screen.awaitLocale("en")
                awaitVisible("Bench Press")
                screen.assertDraft(before)
                assertArrayEquals(bytes, file.readBytes())
                assertTrue(workouts.listFiles().isNullOrEmpty())
                assertTrue(recovery.listFiles().isNullOrEmpty())
                before
            }

            // Launch a new Activity and ViewModel to exercise recovery from private storage.
            ActivityScenario.launch(MainActivity::class.java).use { screen ->
                screen.awaitLocale("en")
                screen.assertDraft(staged)
                screen.edit { log(0, staged.exercises.first().rows.first().id) {} }
                val logged = screen.current()
                assertNotNull(logged.startedAt)
                assertTrue(drafts.listFiles().isNullOrEmpty())
                val file = File(vault, staged.path)
                val bytes = file.readBytes()
                val rest = RestTimerService.window.value
                assertTrue(rest.end > SystemClock.elapsedRealtime())
                // Alternate scripts to ensure every assertion observes fresh resources.
                // The explicit English fallback makes this deterministic on a Chinese system.
                for ((tag, expected) in listOf("zh-SG" to "zh-Hans", "zh-TW" to "en",
                    "zh-Hans" to "zh-Hans", "zh-Hant-HK" to "en")) {
                    val requested = LocaleList.forLanguageTags("$tag,en-US")
                    manager.applicationLocales = requested
                    screen.awaitLocale(expected)
                    assertEquals(requested, manager.applicationLocales)
                    awaitVisible(if (expected == "en") "Bench Press" else "卧推")
                    screen.assertDraft(logged)
                    assertEquals(rest, RestTimerService.window.value)
                    assertArrayEquals(bytes, file.readBytes())
                }
                screen.edit { finish() }
                val saved = file.readBytes()
                manager.applicationLocales = LocaleList.forLanguageTags("zh-Hans,en-US")
                screen.awaitLocale("zh-Hans")
                screen.onActivity { activity ->
                    val history = activity.model().vault.snapshot.history
                    val entry = history.workouts.single()
                    assertEquals(staged.path, entry.path)
                    assertEquals("周一卧推", entry.title)
                    assertEquals("今天不加重量", entry.document.sessionNote)
                    assertEquals("Bench Press", history.records.single().exercise)
                    val set = history.previous("Bench Press", 0).single()
                    assertEquals("62.5 kg × 8", set.label(WeightUnit.Kg))
                    assertEquals("底部停一秒", set.note)
                }
                assertArrayEquals(saved, file.readBytes())
                assertEquals(1, workouts.listFiles()!!.size)
                assertTrue(recovery.listFiles().isNullOrEmpty())
            }
        } finally {
            manager.applicationLocales = original
            instrumentation.runOnMainSync { RestTimerService.cancel(context) }
            folders.forEach { folder -> folder.listFiles()?.filter { it.isFile }?.forEach { it.delete() } }
        }
    }

    private fun MainActivity.model() = ViewModelProvider(this)[SyntaxViewModel::class.java]

    private fun ActivityScenario<MainActivity>.awaitLocale(expected: String) {
        await("app resources for $expected") {
            var ready = false
            onActivity { activity ->
                val model = activity.model()
                ready = model.ready && !model.busy && !model.refreshing &&
                    activity.getString(R.string.catalog_locale) == expected &&
                    activity.getString(R.string.ui_train) == (if (expected == "en") "Train" else "训练")
            }
            ready
        }
    }

    private fun ActivityScenario<MainActivity>.edit(action: SyntaxViewModel.() -> Unit) {
        onActivity { it.model().action() }
        await("workout edit") {
            var idle = false
            onActivity { idle = !it.model().busy }
            idle
        }
    }

    private fun ActivityScenario<MainActivity>.current(): ActiveWorkout {
        var snapshot: ActiveWorkout? = null
        onActivity { snapshot = it.model().workout }
        return requireNotNull(snapshot)
    }

    private fun ActivityScenario<MainActivity>.assertDraft(expected: ActiveWorkout) {
        val actual = current()
        assertEquals(expected.id, actual.id)
        assertEquals(expected.startedAt, actual.startedAt)
        assertEquals(expected.inputUnit, actual.inputUnit)
        assertEquals(expected.document.formatted, actual.document.formatted)
        assertEquals(expected.exercises, actual.exercises)
    }

    private fun awaitVisible(label: String) {
        var diagnostic = "no active window"
        await("visible exercise label '$label'", { diagnostic }) {
            val root = instrumentation.uiAutomation.rootInActiveWindow
            val window = root?.packageName?.toString()
            if (root == null || window != context.packageName) {
                diagnostic = "active window package=$window"
                false
            } else {
                // Only inspect our isolated fixture. Never print another app's accessibility tree.
                val labels = mutableListOf<String>()
                root.collectVisibleText(labels)
                diagnostic = "visible text=${labels.take(24)}"
                label in labels
            }
        }
        Log.i("LocaleWorkoutTest", "Verified visible exercise '$label'")
    }

    private fun AccessibilityNodeInfo.collectVisibleText(labels: MutableList<String>) {
        if (isVisibleToUser) text?.toString()?.lines()?.forEach { labels.add(it.trim()) }
        for (i in 0 until childCount) getChild(i)?.collectVisibleText(labels)
    }

    private fun await(description: String, diagnostic: () -> String = { "" }, ready: () -> Boolean) {
        val deadline = SystemClock.uptimeMillis() + 60_000
        do {
            instrumentation.waitForIdleSync()
            if (ready()) return
            SystemClock.sleep(50)
        } while (SystemClock.uptimeMillis() < deadline)
        fail("Timed out waiting for $description ${diagnostic()}")
    }
}
