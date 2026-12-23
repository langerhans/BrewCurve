@file:OptIn(ExperimentalTextApi::class)

package com.brewlog.app.ui.theme

import androidx.compose.material3.Typography
import androidx.compose.ui.text.ExperimentalTextApi
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontVariation
import androidx.compose.ui.text.font.FontWeight
import com.brewlog.app.R

private fun nunito(weight: FontWeight) =
    Font(R.font.nunito, weight, variationSettings = FontVariation.Settings(FontVariation.weight(weight.weight)))

/** Nunito (SIL Open Font License, assets/licenses): Android has no rounded system font. Its digits all have one width. */
val RoundedFont = FontFamily(
    nunito(FontWeight.Normal), nunito(FontWeight.Medium), nunito(FontWeight.SemiBold), nunito(FontWeight.Bold),
)

val BrewCurveTypography = Typography().run {
    fun TextStyle.rounded() = copy(fontFamily = RoundedFont)
    Typography(
        displayLarge = displayLarge.rounded(), displayMedium = displayMedium.rounded(), displaySmall = displaySmall.rounded(),
        headlineLarge = headlineLarge.rounded(), headlineMedium = headlineMedium.rounded(), headlineSmall = headlineSmall.rounded(),
        titleLarge = titleLarge.rounded(), titleMedium = titleMedium.rounded(), titleSmall = titleSmall.rounded(),
        bodyLarge = bodyLarge.rounded(), bodyMedium = bodyMedium.rounded(), bodySmall = bodySmall.rounded(),
        labelLarge = labelLarge.rounded(), labelMedium = labelMedium.rounded(), labelSmall = labelSmall.rounded(),
    )
}
