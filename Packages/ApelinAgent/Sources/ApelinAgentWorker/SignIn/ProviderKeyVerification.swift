import ApelinProtocol
import Foundation
import KWWKAI

/// Probes a candidate API key in memory until its configured model responds.
enum ProviderKeyVerification {
    static func verify(_ provider: AgentProvider, _ credentials: OAuthCredentials, modelOverride: String? = nil) async throws {
        let source = DeliveredCredentialSource([provider.storeID: credentials])
        let cancellation = CancellationHandle()
        do {
            try await Deadline.within(.seconds(45)) {
                try await withTaskCancellationHandler {
                    let manager = OAuthManager(source: source)
                    let model = modelOverride ?? (ProviderModels.isDeepSeek(credentials) ? ProviderModels.list(provider, credentials: credentials).first : nil)
                    guard let resolved = try await ProviderRegistration.resolve(storeID: provider.storeID, manager: manager, modelOverride: model) else {
                        throw ApelinError(.badRequest, "The provider could not be configured.")
                    }
                    let auth = try await resolved.authResolver?(resolved.model, nil)
                    let verificationMaxTokens = resolved.model.api == "openai-responses" ? 256 : 32
                    let response = try await complete(
                        model: resolved.model,
                        context: Context(messages: [.user(UserMessage(text: "Reply with OK."))]),
                        options: StreamOptions(maxTokens: verificationMaxTokens, maxRetryDelayMs: 0, resolvedAuth: auth, cancellation: cancellation, verbose: false),
                    )
                    try Task.checkCancellation()
                    let hasContent = response.content.contains {
                        switch $0 {
                        case let .text(text): !text.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        case let .thinking(thinking): !thinking.thinking.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        default: false
                        }
                    }
                    // Some Responses-compatible relays use a provider-specific terminal
                    // status that kwwk maps more conservatively than Chat Completions.
                    // A non-error response containing text/thinking is still proof that
                    // the key, endpoint, protocol, and model are usable.
                    let acceptedStop = response.stopReason == .stop || response.stopReason == .length
                    guard hasContent && (acceptedStop || resolved.model.api == "openai-responses" && response.stopReason != .error) else {
                        throw ApelinError(.unavailable, "The provider returned no response.")
                    }
                } onCancel: {
                    cancellation.cancel()
                }
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // Never echo provider error bodies back to the app — they may mirror submitted keys.
            throw ApelinError(.unavailable, "Unable to verify this provider. Check the API key, endpoint and model, then try again.")
        }
    }
}
