import AntigravityProvider
import ClaudeProvider
import CodexProvider
import CursorProvider
import DoubaoProvider
import GrokProvider
import TokenJarCore

public enum TokenJarProviderRegistry {
    /// Returns the reviewed sources in the fixed Provider order.
    public static func defaultAdapters() -> [any ProviderAdapter] {
        [
            CodexAdapter(),
            ClaudeAdapter(),
            GrokAdapter(),
            CursorAdapter(),
            DoubaoAdapter(),
            AntigravityAdapter(),
        ]
    }
}
