package com.yuanjiasu.syntax.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.unit.dp
import com.yuanjiasu.syntax.domain.taxonomyToken
import com.yuanjiasu.syntax.domain.taxonomyLabel

@Composable
internal fun MuscleMapView(primary: List<String>, secondary: List<String>) {
    val main = remember(primary) { primary.flatMap(::regionsFor).toSet() }
    val other = remember(secondary) { secondary.flatMap(::regionsFor).toSet() }
    SyntaxCard {
        SectionLabel("Muscles")
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(Space.lg)) {
            MuscleFigure("Front", Front + Shared, main, other, Modifier.weight(1f))
            MuscleFigure("Back", Back + Shared, main, other, Modifier.weight(1f))
        }
        MuscleLegend("Primary", primary, colors[Tone.Accent])
        MuscleLegend("Secondary", secondary, colors[Tone.Accent].copy(alpha = 0.38f))
    }
}

@Composable
private fun MuscleFigure(
    label: String, regions: List<Region>, primary: Set<String>, secondary: Set<String>, modifier: Modifier,
) {
    val palette = colors
    Column(modifier, horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(Space.xs)) {
        Canvas(Modifier.fillMaxWidth().height(190.dp)) {
            val factor = minOf(size.width / 106, size.height / 202)
            withTransform({
                translate(size.width / 2, (size.height - 198 * factor) / 2)
                scale(factor, factor, pivot = Offset.Zero)
            }) {
                drawPath(Outline, palette[Tone.Surface2])
                drawPath(Outline, palette[Tone.Ink3], style = Stroke(0.7f))
                regions.forEach { region ->
                    val tint = when (region.muscle) {
                        in primary -> palette[Tone.Accent]
                        in secondary -> palette[Tone.Accent].copy(alpha = 0.38f)
                        else -> palette[Tone.Ink3].copy(alpha = 0.24f)
                    }
                    drawPath(region.path, tint)
                }
            }
        }
        Muted(label)
    }
}

@Composable
private fun MuscleLegend(label: String, names: List<String>, tint: Color) {
    if (names.isEmpty()) return
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Space.sm)) {
        Box(Modifier.size(8.dp).background(tint, CircleShape))
        Column {
            Muted(label)
            Text(names.joinToString(", ") { it.taxonomyLabel() })
        }
    }
}

private fun regionsFor(name: String): List<String> = when (val key = name.taxonomyToken()) {
    "back" -> listOf("upper-back", "lats", "lower-back", "traps")
    "shoulders", "delts" -> listOf("front-delts", "side-delts", "rear-delts")
    "arms" -> listOf("biceps", "triceps", "forearms")
    "legs" -> listOf("quads", "hamstrings", "glutes", "calves", "adductors", "abductors", "hip-flexors")
    "abs", "abdominals" -> listOf("core")
    "pecs" -> listOf("chest")
    else -> listOf(key)
}

private class Region(val muscle: String, vararg coordinates: Int) {
    val path = contour(points(coordinates)).apply {
        addPath(contour(points(coordinates).map { Offset(-it.x, it.y) }))
    }
}

private fun points(coordinates: IntArray): List<Offset> =
    coordinates.asList().chunked(2).map { (x, y) -> Offset(x.toFloat(), y.toFloat()) }

private fun contour(points: List<Offset>): Path = Path().apply {
    points.forEachIndexed { index, point ->
        val next = points[(index + 1) % points.size]
        val midpoint = (point + next) / 2f
        if (index == 0) moveTo(midpoint.x, midpoint.y)
        else quadraticTo(point.x, point.y, midpoint.x, midpoint.y)
    }
    val first = points.first()
    val start = (first + points[1]) / 2f
    quadraticTo(first.x, first.y, start.x, start.y)
    close()
}

private val Outline = points(intArrayOf(
    0, 1, 9, 1, 12, 9, 11, 21, 7, 27, 8, 32,
    20, 36, 31, 39, 36, 48, 38, 64, 41, 77, 46, 92,
    47, 104, 51, 112, 50, 121, 46, 124, 43, 115, 40, 118,
    40, 106, 34, 91, 31, 80, 27, 70, 26, 59, 22, 65, 19, 79,
    23, 92, 24, 108, 21, 126, 18, 143, 18, 153, 19, 164,
    15, 183, 15, 188, 20, 193, 20, 197, 7, 197, 5, 192,
    7, 180, 7, 167, 6, 154, 7, 144, 4, 127, 3, 113, 0, 109,
)).let { half ->
    contour(half + half.asReversed().drop(1).dropLast(1).map { Offset(-it.x, it.y) })
}

private val Front = listOf(
    Region("chest", 2, 39, 15, 38, 25, 44, 22, 54, 12, 59, 2, 55),
    Region("front-delts", 19, 37, 29, 39, 34, 45, 29, 54, 24, 50),
    Region("biceps", 28, 55, 35, 53, 37, 66, 34, 76, 30, 72),
    Region("core", 2, 59, 13, 60, 12, 75, 9, 89, 2, 96),
    Region("obliques", 16, 59, 22, 56, 19, 71, 17, 82, 12, 86),
    Region("hip-flexors", 11, 87, 17, 83, 21, 94, 17, 101, 8, 96),
    Region("quads", 10, 100, 21, 102, 21, 116, 16, 140, 11, 137, 9, 122),
    Region("adductors", 3, 99, 8, 104, 8, 121, 10, 136, 6, 127),
    Region("calves", 15, 150, 18, 159, 15, 173, 12, 180, 13, 162),
)

private val Back = listOf(
    Region("traps", 2, 28, 8, 31, 21, 37, 11, 43, 2, 62),
    Region("rear-delts", 19, 38, 30, 39, 34, 46, 29, 54, 23, 50),
    Region("upper-back", 12, 43, 20, 42, 23, 52, 16, 58, 7, 58),
    Region("lats", 22, 53, 26, 56, 21, 68, 17, 81, 9, 73, 5, 62),
    Region("lower-back", 2, 64, 7, 71, 14, 83, 7, 90, 2, 88),
    Region("triceps", 28, 55, 35, 53, 37, 66, 34, 77, 30, 70),
    Region("glutes", 3, 91, 13, 85, 21, 92, 22, 105, 15, 112, 7, 108),
    Region("hamstrings", 6, 111, 13, 115, 21, 110, 18, 129, 14, 142, 8, 133),
    Region("calves", 10, 147, 16, 147, 18, 160, 15, 174, 11, 182, 7, 164),
)

private val Shared = listOf(
    Region("neck", 2, 23, 7, 23, 7, 31, 13, 35, 2, 34),
    Region("side-delts", 32, 43, 35, 46, 36, 54, 31, 54, 30, 51),
    Region("forearms", 34, 79, 39, 76, 44, 92, 45, 104, 41, 102, 36, 89),
    Region("abductors", 19, 84, 22, 89, 24, 100, 22, 111, 19, 99),
)
