package com.yuanjiasu.syntax

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri

internal object LegalLinks {
    const val privacy = "https://syntax.fitness/privacy.html"
    const val terms = "https://syntax.fitness/terms.html"
    const val support = "https://syntax.fitness/support.html"

    fun open(context: Context, url: String): Boolean = try {
        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
        true
    } catch (_: ActivityNotFoundException) {
        false
    }
}
