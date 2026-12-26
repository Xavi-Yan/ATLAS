import SwiftUI
import Testing
@testable import Atlas

@MainActor
@Suite("Map panel")
struct MapPanelTests {
    private func configuredSheet() -> SheetState {
        let sheet = SheetState()
        sheet.reduceMotion = true
        sheet.configure(fullHeight: 874, safeTop: 62, safeBottom: 83)
        return sheet
    }

    @Test("The three heights are ordered and the tallest fits on screen")
    func heights() {
        let sheet = configuredSheet()
        #expect(sheet.height(.compact) < sheet.height(.medium))
        #expect(sheet.height(.medium) < sheet.height(.large))
        #expect(sheet.height(.large) <= 874 - 62)
    }

    @Test("Laying out another page with the same frame keeps the panel where it was")
    func keepsPositionAcrossPages() {
        let sheet = configuredSheet()
        sheet.set(.large)
        let before = sheet.currentHeight
        sheet.configure(fullHeight: 874, safeTop: 62, safeBottom: 83)
        #expect(sheet.detent == .large)
        #expect(sheet.currentHeight == before)
    }

    @Test("Releasing a drag snaps to the nearest height")
    func dragSnaps() {
        let sheet = configuredSheet()
        sheet.endDrag(translation: 230, predicted: 230)
        #expect(sheet.detent == .compact)
        sheet.endDrag(translation: -480, predicted: -480)
        #expect(sheet.detent == .large)
        #expect(sheet.dragOffset == 0)
    }

    @Test("An interrupted drag still snaps to a height")
    func interruptedDragSettles() {
        let sheet = configuredSheet()
        sheet.dragOffset = -49
        sheet.settle()
        #expect(sheet.dragOffset == 0)
        #expect(sheet.currentHeight == sheet.height(.medium))
    }

    @Test("Dragging content up raises the panel first, then scrolls the content")
    func contentDragUp() {
        let sheet = configuredSheet()
        let distance = sheet.height(.large) - sheet.height(.medium)
        #expect(sheet.contentDragged(by: -distance / 2, contentIsAtTop: true))
        #expect(sheet.currentHeight == sheet.height(.medium) + distance / 2)
        #expect(sheet.contentDragged(by: -distance, contentIsAtTop: true))
        #expect(sheet.detent == .large && sheet.dragOffset == 0)
        #expect(!sheet.contentDragged(by: -10, contentIsAtTop: true))
    }

    @Test("Dragging content down scrolls to its top first, then lowers the panel")
    func contentDragDown() {
        let sheet = configuredSheet()
        sheet.set(.large)
        #expect(!sheet.contentDragged(by: 40, contentIsAtTop: false))
        #expect(sheet.currentHeight == sheet.height(.large))
        #expect(sheet.contentDragged(by: 40, contentIsAtTop: true))
        #expect(sheet.currentHeight == sheet.height(.large) - 40)
    }

    @Test("A flick on the content moves to the next height; a slow release snaps back")
    func contentFlick() {
        let sheet = configuredSheet()
        _ = sheet.contentDragged(by: -30, contentIsAtTop: true)
        sheet.endContentDrag(velocity: -900)
        #expect(sheet.detent == .large)
        _ = sheet.contentDragged(by: 30, contentIsAtTop: true)
        sheet.endContentDrag(velocity: 900)
        #expect(sheet.detent == .medium)
        _ = sheet.contentDragged(by: 30, contentIsAtTop: true)
        sheet.endContentDrag(velocity: 20)
        #expect(sheet.detent == .medium && sheet.dragOffset == 0)
    }

    @Test("Opened pages go back one at a time, or straight to the first page")
    func pageStack() {
        let id = UUID()
        var path: [FriendsRoute] = []
        path.open(.friend(id))
        path.open(.friend(id))
        #expect(path.count == 1)
        path.open(.trip(id))
        path.goBack()
        #expect(path == [.friend(id)])
        path.open(.trip(id))
        path.goToRoot()
        path.goBack()
        #expect(path.isEmpty)
    }

    @Test("Worldwide travel is centered in the part of the map above the panel")
    func fitsWorldAbovePanel() {
        let map = MapController()
        map.viewSize = CGSize(width: 402, height: 874)
        map.insets = EdgeInsets(top: 86, leading: 36, bottom: 461, trailing: 66)
        map.fit([CGPoint(x: 0.1, y: 0.3), CGPoint(x: 0.55, y: 0.5)], animated: false)
        let screenY = (0.4 - map.camera.center.y) * map.camera.scale + 437
        #expect(abs(screenY - (86 + (874 - 86 - 461) / 2)) < 1)
        #expect(map.camera.zoom >= map.minZoom)
    }
}
