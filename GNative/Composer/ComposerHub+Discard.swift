import GNCore
import GNWeb

extension ComposerHub {
    /// Discard Draft (the trash button, ⇧⌘D): the composer closes, the Gmail draft is deleted and a toast offers Undo, which
    /// brings the message back as it was (and saves it again).
    func discard(_ model: ComposerModel) {
        let session = sessions[model.id]
        detach(model)
        guard !model.isBlank, let session else {
            release(model)
            handle(.discard(draftID: model.id), model: model)
            return
        }
        session.stop()
        Task { [weak self] in
            let html = await session.controller.html()
            let text = await session.controller.plainText()
            guard let self else { return }
            let draft = model.snapshot(html: html, plainText: text)
            release(model)
            handle(.discard(draftID: model.id), model: model)
            main.toasts.show(
                ToastRequest(kind: .undoable, message: "Draft discarded", accountID: model.accountID, actionTitle: "Undo", duration: 8)
            ) { [weak self] in
                guard let self else { return }
                reopen(model, with: draft)
                handle(.saveDraft(draft), model: model)
            }
        }
    }
}
