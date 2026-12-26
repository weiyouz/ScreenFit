import Foundation

extension DesktopTests {
    static func checkTrial() {
        let model = Coordinator()
        let original = model.settings.devices[0]
        var draft = original
        draft.width = 2560
        draft.height = 1600
        Fake.trusted = true
        Fake.previousRunning = false
        model.registerHotkey = { true }
        Fake.verify(!model.beginTrial(draft), "no trial before an active connection")
        model.start()
        wait(10, "connection before trial") { model.matched }
        let count = Fake.offEvents
        Fake.verify(!model.beginTrial(original), "reject unchanged dimensions")
        Fake.verify(model.beginTrial(draft), "start trial")
        let ticket = model.trialState!.id
        Fake.verify(!model.keepTrial(ticket), "cannot confirm an unverified display")
        wait(10, "video verified") { model.trialState?.ready == true }
        Fake.verify(model.settings.devices[0] == original && ConfigStore.shared.config.devices[0] == original,
                    "no writes while trying")
        Fake.verify(!model.keepTrial("wrong-id"), "stale preview")
        model.cancelTrial()
        wait(10, "cancel previous display") { model.matched && original.sameScreen(as: model.display.current) }
        Fake.verify(model.beginTrial(draft), "restart preview")
        wait(28, "native timeout without a web view") {
            model.trialState == nil && model.matched && original.sameScreen(as: model.display.current)
        }
        Fake.verify(!model.keepTrial(ticket), "late keep")
        print("PASS preview needs a verified stream, cancel, stale confirmation and 20-second native timeout")
        Fake.verify(model.beginTrial(draft), "start for write failure")
        wait(10, "preview before failed save") { model.trialState?.ready == true }
        ConfigStore.shared.failWrite = true
        Fake.verify(!model.keepTrial(model.trialState!.id), "save refused")
        ConfigStore.shared.failWrite = false
        wait(10, "restored after failed save") { model.matched && original.sameScreen(as: model.display.current) }
        Fake.verify(model.beginTrial(draft), "start and confirm")
        wait(10, "verified before save") { model.trialState?.ready == true }
        Fake.verify(model.keepTrial(model.trialState!.id), "save preview")
        Fake.verify(model.settings.devices[0] == draft && ConfigStore.shared.config.devices[0] == draft,
                    "explicit keep persists device")
        Fake.verify(model.beginTrial(original), "start before handoff")
        Fake.label = .identified("Pad B")
        wait(14, "handoff cancels preview") { model.trialState == nil && model.display.current?.name == "Pad B" && model.matched }
        Fake.verify(model.settings.devices[0] == draft, "handover must not save a preview")
        Fake.verify(Fake.offEvents == count, "no extra physical screen switches")
        model.restorePhysical()
        wait(12, "restore after preview and handoff") { model.display.idle && Fake.layout == [1: .zero] }
        Fake.verify(Fake.offEvents == Fake.restored, "all display operations have been paired")
        print("PASS save failure rollback, confirmed persistence, handover and restoration after a trial")
    }
}
