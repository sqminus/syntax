package com.yuanjiasu.syntax

import org.junit.Assert.assertEquals
import org.junit.Test

class AppSettingsTest {
    @Test fun freshSettingsUseMonoPalette() {
        assertEquals(Palette.Mono, AppSettings().palette)
    }
}
