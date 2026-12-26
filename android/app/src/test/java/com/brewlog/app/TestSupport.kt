package com.brewlog.app

import com.brewlog.app.analysis.AdviceNet
import com.brewlog.app.domain.Lang
import com.brewlog.app.domain.Recipe
import com.brewlog.app.domain.RecipeLibrary
import com.brewlog.app.scale.ScaleCommands
import java.io.File

/** The weights and the English words of the brew tips, as the app loads them when it starts. */
fun loadAdvice() {
    AdviceNet.load(File("../../Shared/advice.json").readText())
    loadLanguage("en")
}

fun loadLanguage(language: String) = Lang.load(language) { File("../../Shared/lang/$it.json").readText() }

/** The recipes the app ships with. */
fun bundledRecipes(): List<Recipe> = RecipeLibrary.parse(File("../../Shared/recipes.json").readText())

/** Notes what it is told to do. */
class FakeScale(override val isReady: Boolean = true) : ScaleCommands {
    val commands = mutableListOf<String>()
    override fun tare() { commands += "tare" }
    override fun prepareForBrew(recipe: Recipe) { commands += "prepare" }
    override fun prepareForDosing(dose: Double) { commands += "dose" }
    override fun dosingFinished() { commands += "doseDone" }
    override fun brewStarted() { commands += "start" }
    override fun brewFinished() { commands += "stop" }
}
