package com.yuanjiasu.syntax.integrations

import com.yuanjiasu.syntax.domain.VaultDay
import com.yuanjiasu.syntax.sdk.ScheduleEntryRecord
import com.yuanjiasu.syntax.sdk.ScheduleStatusView
import com.yuanjiasu.syntax.vault.PlanEntry
import com.yuanjiasu.syntax.vault.VaultRepository
import com.yuanjiasu.syntax.vault.bytes
import com.yuanjiasu.syntax.vault.digest
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZoneOffset
import java.util.UUID
import org.json.JSONObject

internal const val calendarPrefix = "https://syntax.fitness/share/start/#"

internal fun startToken(url: String): UUID? {
    val token = runCatching { UUID.fromString(url.removePrefix(calendarPrefix)) }.getOrNull()
    return token?.takeIf { url == calendarPrefix + it }
}

internal data class CalendarPlan(val entry: ScheduleEntryRecord, val plan: PlanEntry) {
    val key get() = entry.id?.let { "id/$it" } ?: "day/${entry.date}"
    val date get() = VaultDay.require(entry.date)
    fun slot(zone: ZoneId): CalendarSlot {
        val time = entry.start?.let(LocalTime::parse)
        val start = time?.let { date.atTime(it).atZone(zone) } ?: date.atStartOfDay(ZoneOffset.UTC)
        val end = if (time == null) start.plusDays(1) else start.plusMinutes(entry.duration?.toLong() ?: 60)
        val title = if (entry.status == ScheduleStatusView.COMPLETED) "✅ ${entry.title}" else entry.title
        return CalendarSlot(title, start.toInstant().toEpochMilli(), end.toInstant().toEpochMilli(),
            if (time == null) "UTC" else zone.id, time == null, plan.plan.exercises.size,
            entry.duration?.toInt() ?: if (time == null) null else 60)
    }
}

internal data class CalendarSlot(
    val title: String, val start: Long, val end: Long, val zone: String, val allDay: Boolean,
    val count: Int, val minutes: Int?,
)

internal data class EventBinding(val calendar: Long, val token: UUID = UUID.randomUUID(),
    val event: Long? = null, val revision: String? = null, val pendingToken: UUID? = null,
    val start: Long? = null, val pendingRevision: String? = null) {
    val link get() = calendarPrefix + (pendingToken ?: token)
    val ownershipLinks get() = setOf(calendarPrefix + token, link)

    fun prepareLegacyRevision(next: String, provider: CalendarEvents): EventBinding {
        if (pendingToken == null && revision == next) return this
        if (pendingToken != null && pendingRevision == next) return this
        val current = if (pendingToken != null && provider.ownedToken(this) == pendingToken) {
            copy(token = pendingToken, revision = pendingRevision)
        } else this
        return current.copy(pendingToken = UUID.randomUUID(), pendingRevision = next)
    }
}

internal interface CalendarEvents {
    fun save(binding: EventBinding, slot: CalendarSlot): Long
    fun remove(binding: EventBinding, today: LocalDate)
    fun ownedToken(binding: EventBinding): UUID?
    fun exists(binding: EventBinding): Boolean = ownedToken(binding) != null
}

internal class CalendarLedger(var selected: Long? = null,
    val events: MutableMap<String, EventBinding> = mutableMapOf()) {
    fun resolve(token: UUID, plans: List<CalendarPlan>, today: LocalDate, provider: CalendarEvents): PlanEntry? {
        val (key, binding) = events.entries.singleOrNull { it.value.token == token } ?: return null
        if (selected != binding.calendar || binding.event == null || binding.pendingToken != null) return null
        val plan = plans.singleOrNull { it.key == key } ?: return null
        if (plan.entry.status != ScheduleStatusView.PLANNED || plan.date < today ||
            plan.plan.digest != binding.revision || plan.plan.plan.exercises.isEmpty()) return null
        return plan.plan.takeIf { provider.exists(binding) }
    }

    fun publish(plans: List<CalendarPlan>, today: LocalDate, zone: ZoneId,
        provider: CalendarEvents, persist: () -> Unit) {
        require(plans.distinctBy { it.key }.size == plans.size && plans.distinctBy { it.date }.size == plans.size)
        val wanted = plans.filter { plan ->
            if (plan.entry.status == ScheduleStatusView.SKIPPED || plan.date >= today.plusDays(28)) return@filter false
            if (plan.date >= today) return@filter true
            val binding = events[plan.key] ?: return@filter false
            if (plan.date != today.minusDays(1) || plan.entry.start == null ||
                binding.calendar != selected || binding.event == null) return@filter false
            val slot = plan.slot(zone)
            (binding.start == null || binding.start == slot.start) &&
                slot.end > today.atStartOfDay(zone).toInstant().toEpochMilli() && provider.exists(binding)
        }.associateBy { it.key }
        for ((key, binding) in events.toMap()) {
            if (binding.calendar == selected && key in wanted) continue
            provider.remove(binding, today)
            events.remove(key)
            persist()
        }
        val calendar = selected ?: return
        for ((key, plan) in wanted) {
            if (key !in events && plan.entry.status == ScheduleStatusView.COMPLETED) continue
            val revision = plan.plan.digest
            val current = events[key] ?: EventBinding(calendar, revision = revision)
            val binding = if (plan.entry.id == null) current.prepareLegacyRevision(revision, provider) else current
            if (binding.event == null || binding.pendingToken != null) {
                events[key] = binding
                persist()
            }
            val slot = plan.slot(zone)
            val id = provider.save(binding, slot)
            events[key] = binding.copy(event = id, revision = revision, start = slot.start,
                token = binding.pendingToken ?: binding.token, pendingToken = null, pendingRevision = null)
            persist()
        }
    }

    fun encode(): String {
        val records = JSONObject()
        events.forEach { (key, item) ->
            records.put(key, JSONObject().put("calendar", item.calendar).put("token", item.token.toString())
                .put("event", item.event).put("revision", item.revision)
                .put("pendingToken", item.pendingToken?.toString()).put("start", item.start)
                .put("pendingRevision", item.pendingRevision))
        }
        return JSONObject().put("selected", selected).put("events", records).toString()
    }

    companion object {
        fun decode(text: String): CalendarLedger {
            val data = JSONObject(text)
            val ledger = CalendarLedger(if (data.has("selected")) data.getLong("selected") else null)
            val records = data.getJSONObject("events")
            for (key in records.keys()) {
                val item = records.getJSONObject(key)
                ledger.events[key] = EventBinding(item.getLong("calendar"), UUID.fromString(item.getString("token")),
                    if (item.has("event")) item.getLong("event") else null,
                    if (item.has("revision")) item.getString("revision") else null,
                    if (item.has("pendingToken")) UUID.fromString(item.getString("pendingToken")) else null,
                    if (item.has("start")) item.getLong("start") else null,
                    if (item.has("pendingRevision")) item.getString("pendingRevision") else null)
            }
            return ledger
        }
    }
}

internal data class CalendarState(val selected: Long? = null, val choices: Map<Long, String> = emptyMap(),
    val failed: Boolean = false, val denied: Boolean = false)

internal class CalendarSync(private val context: android.content.Context) {
    private val rows = ProviderRows(context)
    private val provider = DeviceCalendar(rows)
    private val storage = context.getSharedPreferences("deviceCalendars", android.content.Context.MODE_PRIVATE)

    private fun ledger(key: String) = storage.getString(key, null)?.let(CalendarLedger::decode) ?: CalendarLedger()

    fun refresh(repo: VaultRepository, choice: Long? = null): CalendarState {
        val key = repo.storage.id.bytes().digest()
        fun persist(ledger: CalendarLedger) { check(storage.edit().putString(key, ledger.encode()).commit()) }
        var state = CalendarState()
        return try {
            val ledger = ledger(key)
            if (choice != null) {
                ledger.selected = choice.takeIf { it >= 0 }
                persist(ledger)
            }
            val publishing = ledger.selected != null || ledger.events.isNotEmpty()
            state = CalendarState(ledger.selected, denied = !rows.allowed && publishing)
            if (!rows.allowed) return state
            state = state.copy(choices = rows.choices())
            if (!publishing) return state
            check(ledger.selected == null || ledger.selected in state.choices)
            val plans = if (ledger.selected == null) emptyList() else repo.calendarPlans()
            ledger.publish(plans, LocalDate.now(), ZoneId.systemDefault(), provider) { persist(ledger) }
            state
        } catch (_: Exception) {
            state.copy(failed = true)
        }
    }

    fun resolve(repo: VaultRepository, url: String): PlanEntry? {
        val token = startToken(url) ?: return null
        if (!rows.allowed) return null
        return ledger(repo.storage.id.bytes().digest()).resolve(token, repo.calendarPlans(), LocalDate.now(), provider)
    }
}
