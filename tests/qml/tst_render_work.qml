import QtQuick
import QtTest
import "../../features/appearance" as Appearance
import "../../features/livewallpaper" as Live

TestCase {
    name: "RenderWork"

    Component { id: deckComponent; Appearance.FanDeck {} }
    Component { id: audioComponent; Live.LiveAudio {} }

    function test_deck_reuses_slots() {
        var deck = createTemporaryObject(deckComponent, this)
        deck.model = Array.from({length: 500}, (_, i) => ({name: "item" + i}))
        var slots = deck.children.filter(child => child.entryIndex !== undefined)
        compare(slots.length, deck.capacity)
        for (var current of [0, 3, 4, 17, 499, 498, 12, 0]) {
            deck.currentIndex = current
            var indices = []
            for (var slot of slots) {
                if (!slot.near) continue
                compare(slot.modelData.name, "item" + slot.entryIndex)
                compare(slot.focused, slot.entryIndex === current)
                indices.push(slot.entryIndex)
            }
            var first = Math.max(0, current - deck.behindCount)
            var last = Math.min(deck.model.length - 1, current + deck.aheadCount)
            compare(indices.sort((a, b) => a - b), Array.from({length: last - first + 1}, (_, i) => first + i))
        }
        deck.model = [{name: "only"}]
        compare(deck.children.filter(child => child.near).length, 1)
        deck.model = []
        compare(deck.children.filter(child => child.near).length, 0)
    }

    function test_silent_audio_keeps_time_without_repacking() {
        var audio = createTemporaryObject(audioComponent, this)
        var fast = audio.packed
        var slow = audio.packedSlow
        audio.step(0.01)
        verify(audio.packed === fast && audio.packedSlow === slow)
        compare(audio.elapsed, 0.01)
        audio.spectrum = [100, 50]
        audio.step(0.01)
        fuzzyCompare(audio.packed[0].x, 1 - Math.exp(-0.22), 0.000001)
        fuzzyCompare(audio.packedSlow[0].y, 0.5 * (1 - Math.exp(-0.03)), 0.000001)
        audio.spectrum = []
        audio.step(0.01)
        fuzzyCompare(audio.packed[0].x, (1 - Math.exp(-0.22)) * Math.exp(-0.05), 0.000001)
    }
}
