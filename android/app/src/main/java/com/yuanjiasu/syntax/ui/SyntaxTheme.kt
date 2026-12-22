package com.yuanjiasu.syntax.ui

import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.view.WindowCompat
import com.yuanjiasu.syntax.AppSettings
import com.yuanjiasu.syntax.DEFAULT_PALETTE
import com.yuanjiasu.syntax.ThemeMode

internal val LocalSyntaxColors = staticCompositionLocalOf { SyntaxColors(DEFAULT_PALETTE, false) }
internal val colors: SyntaxColors
    @Composable @ReadOnlyComposable get() = LocalSyntaxColors.current

internal object Space {
    val xs = 4.dp
    val sm = 8.dp
    val md = 12.dp
    val lg = 16.dp
    val xl = 24.dp
    val section = 28.dp
}

// UIKit resolves the reference design token to 17 pt on iOS 26.5.
internal val controlShape = RoundedCornerShape(17.dp)
internal val cardShape = RoundedCornerShape(16.dp)

internal fun syntaxText(size: Int, weight: FontWeight = FontWeight.Normal) =
    TextStyle(fontSize = size.sp, fontWeight = weight, fontFeatureSettings = "tnum", lineHeight = (size + 5).sp)

private val typography = Typography(
    displayLarge = syntaxText(48, FontWeight.Bold), displayMedium = syntaxText(40, FontWeight.Bold),
    displaySmall = syntaxText(34, FontWeight.Bold),
    headlineLarge = syntaxText(34, FontWeight.Bold), headlineMedium = syntaxText(28, FontWeight.SemiBold),
    headlineSmall = syntaxText(23, FontWeight.SemiBold),
    titleLarge = syntaxText(22, FontWeight.SemiBold), titleMedium = syntaxText(17, FontWeight.SemiBold),
    titleSmall = syntaxText(15, FontWeight.SemiBold),
    bodyLarge = syntaxText(17), bodyMedium = syntaxText(15), bodySmall = syntaxText(13),
    labelLarge = syntaxText(15, FontWeight.SemiBold), labelMedium = syntaxText(13, FontWeight.SemiBold),
    labelSmall = syntaxText(11, FontWeight.SemiBold),
)

@Composable
internal fun SyntaxTheme(settings: AppSettings, content: @Composable () -> Unit) {
    val dark = when (settings.theme) {
        ThemeMode.System -> isSystemInDarkTheme()
        ThemeMode.Light -> false
        ThemeMode.Dark -> true
    }
    val tokens = remember(settings.palette, dark) { SyntaxColors(settings.palette, dark) }
    val window = LocalActivity.current?.window
    SideEffect {
        window?.let { WindowCompat.getInsetsController(it, it.decorView) }?.apply {
            isAppearanceLightStatusBars = !dark
            isAppearanceLightNavigationBars = !dark
        }
    }
    val base = if (dark) darkColorScheme() else lightColorScheme()
    val scheme = base.copy(
        primary = tokens[Tone.Accent], onPrimary = tokens[Tone.OnAccent],
        primaryContainer = tokens[Tone.Surface2], onPrimaryContainer = tokens[Tone.Ink1],
        inversePrimary = tokens[Tone.OnAccent], secondary = tokens[Tone.Ink2], onSecondary = tokens[Tone.Surface1],
        secondaryContainer = tokens[Tone.Surface2], onSecondaryContainer = tokens[Tone.Ink1],
        tertiary = tokens[Tone.Selected], onTertiary = tokens[Tone.OnSelected],
        tertiaryContainer = tokens[Tone.Surface2], onTertiaryContainer = tokens[Tone.Ink1],
        background = tokens[Tone.Surface0], onBackground = tokens[Tone.Ink1],
        surface = tokens[Tone.Surface1], onSurface = tokens[Tone.Ink1],
        surfaceVariant = tokens[Tone.Surface2], onSurfaceVariant = tokens[Tone.Ink2],
        surfaceContainerLowest = tokens[Tone.Surface0], surfaceContainerLow = tokens[Tone.Surface1],
        surfaceContainer = tokens[Tone.Surface1], surfaceContainerHigh = tokens[Tone.Surface2],
        surfaceContainerHighest = tokens[Tone.Surface3], surfaceBright = tokens[Tone.Surface2],
        surfaceDim = tokens[Tone.Surface0], surfaceTint = tokens[Tone.Surface1],
        inverseSurface = tokens[Tone.Accent], inverseOnSurface = tokens[Tone.OnAccent],
        outline = tokens[Tone.Ink3], outlineVariant = tokens[Tone.Line],
        error = tokens[Tone.Red], onError = tokens[Tone.OnRed],
        errorContainer = tokens[Tone.Surface2], onErrorContainer = tokens[Tone.Red],
    )
    CompositionLocalProvider(LocalSyntaxColors provides tokens) {
        MaterialTheme(colorScheme = scheme, typography = typography, shapes = Shapes(
            extraSmall = controlShape, small = controlShape, medium = cardShape, large = cardShape,
            extraLarge = cardShape), content = content)
    }
}
