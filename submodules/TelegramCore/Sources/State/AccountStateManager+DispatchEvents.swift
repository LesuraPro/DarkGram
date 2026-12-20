import SGSimpleSettings
import Foundation
import Postbox
import SwiftSignalKit
internal import TelegramApi
import MtProtoKit

extension AccountStateManager.Impl {
    /// Delivers one batch of account events to their pipes and subscribers, in three steps, the last two on the queue:
    /// part of them at once; the notification messages, read in a Postbox transaction, when that transaction delivers
    /// them; and the rest when it completes, which is also when the operation is taken off the head and the next one
    /// starts.
    func runDispatchEvents(operationId: Int32, events: AccountFinalStateEvents) {
        self.operationTimer?.invalidate()
        let completed: () -> Void = { [weak self] in
            if let strongSelf = self {
                if strongSelf.operations.popDispatchEvents(id: operationId) {
                    strongSelf.eventHub.dispatchAfterNotificationMessages(events)
                    if let updatedQts = events.updatedQts {
                        strongSelf.appliedQtsPromise.set(.single(updatedQts))
                    }
                    strongSelf.operations.addIncomingMessageIdsToBarriers(events.addedIncomingMessageIds)
                    strongSelf.startFirstOperation()
                }
            }
        }
        
        let darkGramKeywords = SGSimpleSettings.shared.notifyKeywords.filter({ !$0.isEmpty })
        if !darkGramKeywords.isEmpty {
            let darkGramIncomingIds = events.addedIncomingMessageIds
            let _ = (self.postbox.transaction { transaction -> [Message] in
                var matched: [Message] = []
                for id in darkGramIncomingIds {
                    guard let message = transaction.getMessage(id), !message.text.isEmpty else {
                        continue
                    }
                    let loweredText = message.text.lowercased()
                    if darkGramKeywords.contains(where: { loweredText.contains($0.lowercased()) }) {
                        matched.append(message)
                    }
                }
                return matched
            }
            |> deliverOn(self.queue)).start(next: { [weak self] matched in
                if let strongSelf = self, !matched.isEmpty {
                    strongSelf.darkGramKeywordMessagesPipe.putNext(matched)
                }
            })
        }
        self.eventHub.dispatch(events, completed: completed)
    }
}
