//
//  PreferenceOptionsTests.swift
//  BoardlyTests
//
//  Locks the PLANKA-pref raw value ↔ label mapping so the row's displayed value
//  and the value PATCHed can't silently diverge.
//

import BoardlyKit
import SwiftUI
import Testing
@testable import Boardly

@Suite("Preference option enums")
struct PreferenceOptionsTests {
    @Test("home view maps raw values to labels")
    func homeView() {
        #expect(HomeViewOption.from("groupedProjects") == .grouped)
        #expect(HomeViewOption.from("gridProjects") == .grid)
        #expect(HomeViewOption.grouped.localizedName.key == "Grouped")
        #expect(HomeViewOption.grid.localizedName.key == "Grid")
    }

    @Test("editor mode maps raw values to labels")
    func editorMode() {
        #expect(EditorModeOption.from("wysiwyg") == .wysiwyg)
        #expect(EditorModeOption.from("markup") == .markup)
        #expect(EditorModeOption.markup.localizedName.key == "Markdown")
    }

    @Test("unknown or nil raw value falls back to the PLANKA default")
    func fallback() {
        #expect(HomeViewOption.from(nil) == .grouped)
        #expect(HomeViewOption.from("weird") == .grouped)
        #expect(EditorModeOption.from(nil) == .wysiwyg)
    }

    @Test("app theme maps to color schemes")
    func appTheme() {
        #expect(AppTheme.system.colorScheme == nil)
        #expect(AppTheme.light.colorScheme == .light)
        #expect(AppTheme.dark.colorScheme == .dark)
        #expect(AppTheme.system.localizedName.key == "System")
    }

    @MainActor
    @Test("board timer shows by default and disappears when turned off")
    func boardTimer() throws {
        let json = #"{"id":"c1","boardId":"b1","listId":"l1","name":"Card","stopwatch":{"total":90,"startedAt":null}}"#
        let card = try JSONDecoder().decode(Card.self, from: Data(json.utf8))
        #expect(TimerVisibility.defaultValue)
        #expect(card.boardStopwatch(showsTimer: true)?.total == 90)
        #expect(card.boardStopwatch(showsTimer: false) == nil)
        // Hiding it on boards leaves the card's own timer untouched.
        #expect(card.stopwatchValue?.total == 90)
    }
}
