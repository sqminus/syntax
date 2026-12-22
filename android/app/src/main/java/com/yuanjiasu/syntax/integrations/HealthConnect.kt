package com.yuanjiasu.syntax.integrations

import android.app.Activity
import android.content.Context
import android.os.Bundle
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.metadata.Device
import androidx.health.connect.client.records.metadata.Metadata
import com.yuanjiasu.syntax.LegalLinks
import com.yuanjiasu.syntax.R
import com.yuanjiasu.syntax.domain.ActiveWorkout
import com.yuanjiasu.syntax.sdk.SetBodyView
import java.time.ZoneId

class HealthConnect(private val context: Context) {
    val status get() = HealthConnectClient.getSdkStatus(context)
    val available get() = status == HealthConnectClient.SDK_AVAILABLE

    suspend fun hasWritePermission(): Boolean = available && hasWritePermission(HealthConnectClient.getOrCreate(context))

    private suspend fun hasWritePermission(client: HealthConnectClient): Boolean =
        permission in client.permissionController.getGrantedPermissions()

    suspend fun write(workout: ActiveWorkout) {
        check(available) { "Health Connect is unavailable." }
        val client = HealthConnectClient.getOrCreate(context)
        check(hasWritePermission(client)) {
            "Health Connect exercise permission is off."
        }
        val start = requireNotNull(workout.startedAt)
        val end = requireNotNull(workout.finishAt).coerceAtLeast(start.plusSeconds(1))
        val rules = ZoneId.systemDefault().rules
        val hasLoad = workout.document.exercises.any { ex -> ex.sets.any { it.body is SetBodyView.Load } }
        val type = if (hasLoad) ExerciseSessionRecord.EXERCISE_TYPE_STRENGTH_TRAINING
            else ExerciseSessionRecord.EXERCISE_TYPE_OTHER_WORKOUT
        client.insertRecords(listOf(ExerciseSessionRecord(
            startTime = start, startZoneOffset = rules.getOffset(start), endTime = end,
            endZoneOffset = rules.getOffset(end), exerciseType = type, title = workout.title,
            metadata = Metadata.activelyRecorded(Device(type = Device.TYPE_PHONE), clientRecordId = workout.id),
        )))
    }

    companion object {
        val permission = HealthPermission.getWritePermission(ExerciseSessionRecord::class)
    }
}

class HealthPrivacyActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val text = TextView(this).apply {
            textSize = 18f
            setText(R.string.health_connect_privacy)
        }
        val policy = Button(this).apply {
            setText(R.string.health_connect_privacy_link)
            setOnClickListener {
                if (!LegalLinks.open(this@HealthPrivacyActivity, LegalLinks.privacy)) {
                    Toast.makeText(context, R.string.browser_unavailable, Toast.LENGTH_SHORT).show()
                }
            }
        }
        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(text)
            addView(policy)
        }
        val spacing = (24 * resources.displayMetrics.density).toInt()
        val scroll = ScrollView(this).apply {
            addView(content)
            setPadding(spacing, spacing, spacing, spacing)
        }
        ViewCompat.setOnApplyWindowInsetsListener(scroll) { view, insets ->
            val safe = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout())
            view.setPadding(safe.left + spacing, safe.top + spacing, safe.right + spacing, safe.bottom + spacing)
            insets
        }
        setContentView(scroll)
    }
}
