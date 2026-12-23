package com.brewlog.app

import com.brewlog.app.domain.Bean
import com.brewlog.app.domain.BeanVerdict
import com.brewlog.app.domain.Brew
import com.brewlog.app.domain.BuyAgain
import com.brewlog.app.domain.StarScore
import com.brewlog.app.domain.TasteFeedback
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

class RatingTest {
    private val json = Json { ignoreUnknownKeys = true }

    @Test fun brewsRatedBeforeHalfStarsKeepTheirRating() {
        val brew = json.decodeFromString(Brew.serializer(), """{"id":"a","rating":4,"feedback":["perfect"]}""")
        assertEquals(4.0, brew.score, 0.0)
        assertEquals("Got the best out of it", brew.feedback.single().title)
        assertEquals(TasteFeedback.PERFECT, brew.feedback.single())
        assertNull(json.decodeFromString(Bean.serializer(), """{"name":"Guji"}""").buyAgain)
    }

    @Test fun halfStarsKeepWholeStarsInStep() {
        val brew = Brew().withScore(4.5)
        assertEquals(4, brew.rating)
        assertEquals(4.5, brew.score, 0.0)
        assertEquals(1, Brew().withScore(0.5).rating)
        assertEquals("changed without knowing half stars", 3.0, brew.copy(rating = 3).score, 0.0)
        assertFalse(brew.withScore(0.0).isReviewed)
        assertEquals(listOf("4", "4.5"), listOf(StarScore.text(4.0), StarScore.text(4.5)))
    }

    @Test fun slidingGivesTenths() {
        val brew = Brew().withScore(4.3)
        assertEquals(4, brew.rating)
        assertEquals(4.3, brew.score, 0.0)
        assertEquals("4.3", StarScore.text(brew.score))
        assertEquals(listOf(3.3, 0.5, 0.0), listOf(3.26, 0.1, 0.0).map(StarScore::snapped))
        val old = json.decodeFromString(Brew.serializer(), """{"id":"a","tasteScores":{"body":3}}""")
        assertEquals("whole values from before", mapOf("body" to 3.0), old.tasteScores)
    }

    @Test fun storedAndReadBack() {
        val brew = Brew(tasteScores = mapOf("body" to 2.4)).withScore(3.5)
        assertEquals(brew, json.decodeFromString(Brew.serializer(), json.encodeToString(Brew.serializer(), brew)))
        val bean = Bean(name = "Guji", verdict = BeanVerdict.ORDINARY, buyAgain = BuyAgain.NO)
        assertEquals(bean, json.decodeFromString(Bean.serializer(), json.encodeToString(Bean.serializer(), bean)))
    }
}
