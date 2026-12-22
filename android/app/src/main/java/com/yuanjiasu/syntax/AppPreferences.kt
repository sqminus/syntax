package com.yuanjiasu.syntax

import android.content.Context
import android.net.Uri
import com.yuanjiasu.syntax.domain.WeightUnit

enum class ThemeMode { System, Light, Dark }
enum class Palette { Mono, Paper, Contrast, Slate }

internal object RestChoice {
    val seconds = listOf(60, 90, 120, 180)

    fun label(seconds: Int): String {
        val minutes = seconds / 60
        val rest = seconds % 60
        return when {
            rest == 0 -> "$minutes min"
            minutes == 0 -> "$rest s"
            else -> "$minutes:${rest.toString().padStart(2, '0')}"
        }
    }
}

private const val DEFAULT_REST_SECONDS = 120
internal val DEFAULT_PALETTE = Palette.Mono

data class AppSettings(
    val unit: WeightUnit = WeightUnit.Kg,
    val rest: Int = DEFAULT_REST_SECONDS,
    val theme: ThemeMode = ThemeMode.System,
    val palette: Palette = DEFAULT_PALETTE,
    val vault: Uri? = null,
    val health: Boolean = false,
)

class AppPreferences(context: Context) {
    private val prefs = context.getSharedPreferences("syntax", Context.MODE_PRIVATE)

    fun load() = AppSettings(
        unit = enum("unit", WeightUnit.Kg),
        rest = prefs.getInt("rest", DEFAULT_REST_SECONDS),
        theme = enum("theme", ThemeMode.System),
        palette = enum("palette", DEFAULT_PALETTE),
        vault = prefs.getString("vault", null)?.let(Uri::parse),
        health = prefs.getBoolean("health", false),
    )

    fun save(settings: AppSettings) {
        prefs.edit().putString("unit", settings.unit.name).putInt("rest", settings.rest)
            .putString("theme", settings.theme.name).putString("palette", settings.palette.name)
            .putString("vault", settings.vault?.toString()).putBoolean("health", settings.health)
            .apply()
    }

    private inline fun <reified T : Enum<T>> enum(key: String, default: T): T =
        enumValues<T>().firstOrNull { it.name == prefs.getString(key, null) } ?: default
}
