package com.yuanjiasu.syntax

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import com.yuanjiasu.syntax.ui.SyntaxApp
import com.yuanjiasu.syntax.ui.SyntaxTheme

class MainActivity : ComponentActivity() {
    private val model: SyntaxViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) route(intent)
        enableEdgeToEdge()
        setContent { SyntaxTheme(model.themeSettings) { SyntaxApp(model) } }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        route(intent)
    }

    private fun route(intent: Intent) {
        if (intent.action == Intent.ACTION_VIEW) intent.dataString?.let(model::openCalendar)
    }

    override fun onResume() {
        super.onResume()
        model.refresh()
    }
}
