package org.versecomparer.app

import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.lifecycle.ViewModelProvider
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.versecomparer.core.*

/** Run with the instrumentation suite on an isolated emulator. */
class WorkflowTest {
    @get:Rule val screen = createAndroidComposeRule<MainActivity>()

    @Test fun studyOnPhone() {
        val model = screen.runOnUiThread { ViewModelProvider(screen.activity)[AppViewModel::class.java] }
        screen.waitUntil(45000) { !model.busy && model.bible != null }
        val original = model.input
        val originalOptions = model.options
        val originalContent = model.content
        val originalFormat = model.format
        val originalTranslation = model.translation
        val originalLimit = model.limitVerses
        try {
            screen.runOnIdle {
                model.limitVerses = false
                model.content = ExportContent.VERSES
                model.format = ExportKind.HTML
                model.options = Options(markPhrases = false, concordanceOfPhrases = false)
                model.replaceList("John 3:16\nRomans 5:8")
            }
            screen.waitUntil(30000) { model.ready && model.preview?.docs?.comparison == model.comparison }
            screen.onNodeWithText("Search").performClick()
            screen.onNodeWithText("All words").performClick()
            screen.onNodeWithText("Exact phrase").performClick()
            screen.onNode(hasSetTextAction() and hasText("Words or phrase")).performTextInput("Jesus wept")
            screen.waitUntil(30000) { screen.onAllNodesWithText("John 11:35").fetchSemanticsNodes().isNotEmpty() }
            screen.onNodeWithText("John 11:35").performClick()
            screen.onNodeWithText("Add selected (1)").performClick()
            screen.waitUntil(30000) { model.ready && model.input.contains("John 11:35") }
            screen.runOnIdle {
                model.note("John 3:16", "Example note")
                model.options = model.options.copy(markPhrases = true, wordMatching = WordMatching.STRONGS)
            }
            screen.waitUntil(35000) { model.ready && model.preview?.docs?.comparison?.matching == WordMatching.STRONGS }
            assertTrue(model.preview!!.rows.first().text.contains("Example note"))
            screen.onNodeWithText("Preview").performClick()
            screen.onNodeWithText("Find").performClick()
            screen.onNode(hasSetTextAction() and hasText("Find in preview")).performTextInput("Jesus")
            screen.waitUntil(10000) { screen.onAllNodesWithText("1/", substring = true).fetchSemanticsNodes().isNotEmpty() }
            screen.runOnIdle { model.changeTranslation(Translation.BSB) }
            screen.waitUntil(30000) { model.ready && model.comparison?.matching == WordMatching.EXACT }
            assertEquals(31086, model.bible!!.verses.size)
            assertEquals("Example note", model.options.verseNotes["John 3:16"])
        } catch (failure: Throwable) {
            val tree = screen.onAllNodes(isRoot()).printToString(maxDepth = 8).takeLast(4500)
            throw AssertionError("Screen state at failure: $tree", failure)
        } finally {
            screen.runOnUiThread {
                model.content = originalContent
                model.format = originalFormat
                model.options = originalOptions
                model.limitVerses = originalLimit
                model.input = original
                model.changeTranslation(originalTranslation)
            }
        }
    }
}
