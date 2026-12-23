package com.brewlog.app.domain

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.concurrent.Volatile

/** The words of the app: one file per language in Shared/lang, the same for Lang.swift and web/src/domain/lang.ts (docs/languages.md). */
object Lang {
    val supported = listOf("en", "de")

    var language = "en"
        private set

    /** The English texts with those of the current language over them. */
    @Volatile
    private var texts: Map<String, String> = emptyMap()

    /** The name of each language in itself, for the picker in Settings. */
    fun name(language: String): String = if (language == "de") "Deutsch" else "English"

    /** Switches to [language], or to English when the app doesn't speak it. [read] gives the text of Shared/lang/<language>.json. */
    fun load(language: String, read: (String) -> String) {
        val picked = language.takeIf { it in supported } ?: "en"
        texts = listOf("en", picked).distinct().flatMap { flat(Json.parseToJsonElement(read(it)).jsonObject) }.toMap()
        this.language = picked
    }

    private fun flat(section: JsonObject, path: String = ""): List<Pair<String, String>> = section.flatMap { (key, value) ->
        if (value is JsonObject) flat(value, if (path.isEmpty() && key == "app") "" else "$path$key.")
        else listOf(path + key to value.jsonPrimitive.content)
    }

    internal fun find(key: String): String? = texts[key]
}

private val placeholder = Regex("\\{(\\w+)\\}")

/**
 * The text at a path ("tips.fines.title") or, for the "app" section, of the English text itself: in the current language,
 * else in English, else the key (up to a `|`). `{name}` is replaced by the value for "name".
 */
fun tr(key: String, vararg args: Pair<String, Any>): String {
    val text = Lang.find(key) ?: key.substringBefore('|')
    if (args.isEmpty()) return text
    return placeholder.replace(text) { match -> args.firstOrNull { it.first == match.groupValues[1] }?.second?.toString() ?: match.value }
}

/** A formatted number the way the language writes it: "15.7" → "15,7". Only for what people read. */
fun num(text: String): String = text.replace(".", Lang.find("format.decimal") ?: ".")

fun num1(value: Double): String = num(fmt1(value))
