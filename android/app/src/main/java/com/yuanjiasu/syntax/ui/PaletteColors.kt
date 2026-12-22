package com.yuanjiasu.syntax.ui

import androidx.compose.ui.graphics.Color
import com.yuanjiasu.syntax.Palette

internal enum class Tone {
    Surface0, Surface1, Surface2, Surface3, Ink1, Ink2, Ink3, OnGreen, OnRed, OnSelected, Selected, Green, Blue,
    Red, Yellow, Heat0, Heat1, Heat2, Heat3, Heat4, Line, Accent, OnAccent,
    AccentWash, CatPush, CatPull, CatLegs, CatCardio, CatCore,
}

internal class SyntaxColors(palette: Palette, val dark: Boolean) {
    private val values = base + overrides.getValue(Palette.Mono)

    operator fun get(tone: Tone): Color = when (tone) {
        Tone.AccentWash -> get(Tone.Accent).copy(alpha = if (dark) 0.15f else 0.1f)
        Tone.CatPush -> get(Tone.Red)
        Tone.CatPull -> get(Tone.Blue)
        Tone.CatLegs -> get(Tone.Yellow)
        Tone.CatCardio -> get(Tone.Green)
        Tone.CatCore -> get(Tone.Selected)
        else -> values.getValue(tone).let { if (dark) it.first else it.second }
    }

    private companion object {
        val base = mapOf(
            Tone.Surface0 to (Color(0xFF000000) to Color(0xFFF2F2F7)),
            Tone.Surface1 to (Color(0xFF1C1C1E) to Color(0xFFFFFFFF)),
            Tone.Surface2 to (Color(0xFF2C2C2E) to Color(0xFFE5E5EA)),
            Tone.Surface3 to (Color(0xFF3A3A3C) to Color(0xFFD1D1D6)),
            Tone.Line to (Color(red = 255f / 255f, green = 255f / 255f, blue = 255f / 255f, alpha = 0.08f) to Color(red = 0f / 255f, green = 0f / 255f, blue = 0f / 255f, alpha = 0.06f)),
            Tone.Ink1 to (Color(0xFFFFFFFF) to Color(0xFF000000)),
            Tone.Ink2 to (Color(0xFFA1A1A6) to Color(0xFF5C5C60)),
            Tone.Ink3 to (Color(0xFF7C7C80) to Color(0xFF76767A)),
            Tone.OnGreen to (Color(0xFF000000) to Color(0xFFFFFFFF)),
            Tone.OnRed to (Color(0xFF000000) to Color(0xFFFFFFFF)),
            Tone.OnSelected to (Color(0xFF000000) to Color(0xFFFFFFFF)),
            Tone.Selected to (Color(0xFFBF5AF2) to Color(0xFFAF52DE)),
            Tone.Green to (Color(0xFF30D158) to Color(0xFF1D7A1E)),
            Tone.Blue to (Color(0xFF0A84FF) to Color(0xFF007AFF)),
            Tone.Red to (Color(0xFFFF453A) to Color(0xFFC81E1E)),
            Tone.Yellow to (Color(0xFFFFD60A) to Color(0xFFA15C00)),
            Tone.Heat0 to (Color(0xFF1C1C1E) to Color(0xFFE5E5EA)),
            Tone.Heat1 to (Color(0xFF183656) to Color(0xFFACCAEF)),
            Tone.Heat2 to (Color(0xFF13508F) to Color(0xFF73B0F5)),
            Tone.Heat3 to (Color(0xFF0E6AC7) to Color(0xFF3995FA)),
            Tone.Heat4 to (Color(0xFF0A84FF) to Color(0xFF007AFF)),
        )
        val overrides = mapOf(
            Palette.Mono to mapOf(
                Tone.Surface0 to (Color(0xFF000000) to Color(0xFFF2F2F7)),
                Tone.Surface1 to (Color(0xFF1C1C1E) to Color(0xFFFFFFFF)),
                Tone.Surface2 to (Color(0xFF2C2C2E) to Color(0xFFE5E5EA)),
                Tone.Accent to (Color(0xFFFFFFFF) to Color(0xFF111111)),
                Tone.OnAccent to (Color(0xFF000000) to Color(0xFFFFFFFF)),
                Tone.Green to (Color(0xFF30D158) to Color(0xFF1D7A1E)),
            ),
        )
    }
}
