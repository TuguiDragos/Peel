/// What an app extension plugs into, and what macOS does with one, by the identifier its `Info.plist` names.
public struct ExtensionPoint: Sendable, Hashable {
    public enum Kind: Sendable, Hashable, CaseIterable {
        case finder, fileProviders, sharing, widgets, quickLook, safari, shortcuts, notifications, spotlight, photos,
            messages, network, audio, quickActions, passwords, xcode, photoProjects, smartCards, services, mail, media,
            fileSystems, callDirectory, contacts, singleSignOn
    }

    public let kind: Kind
    public let turnedOnAndOffIn: AppExtension.Switch
    /// What no tag from `pluginkit` means for one, or nil when its tags never say whether one is on: the choice is then
    /// kept elsewhere, as in `NSFileProviderDomain.userEnabled`.
    let untagged: AppExtension.Election?
    /// The category System Settings opens at, when it isn't named after the point.
    let category: String?

    private init(
        _ kind: Kind, _ place: AppExtension.Switch, untagged: AppExtension.Election? = nil, category: String? = nil
    ) {
        self.kind = kind
        self.turnedOnAndOffIn = place
        self.untagged = untagged
        self.category = category
    }

    static let known: [String: Self] = [
        // Login Items & Extensions has a switch for each, and `pluginkit` prints its choice.
        "com.apple.FinderSync": Self(
            .finder, .systemSettings, untagged: .off, category: "com.apple.fileprovider-nonui"
        ),
        "com.apple.share-services": Self(.sharing, .systemSettings, untagged: .off),
        "com.apple.ui-services": Self(.quickActions, .systemSettings, untagged: .off),
        "com.apple.photo-editing": Self(.photos, .systemSettings, untagged: .off),
        "com.apple.photo-project": Self(.photoProjects, .systemSettings, untagged: .off),
        "com.apple.callkit.call-directory": Self(.callDirectory, .systemSettings, untagged: .off),
        "com.apple.networkextension.app-proxy": Self(.network, .systemSettings, untagged: .off),
        "com.apple.quicklook.preview": Self(.quickLook, .systemSettings, untagged: .on),
        "com.apple.dt.Xcode.extension.source-editor": Self(.xcode, .systemSettings, untagged: .asItCame),
        // It has a switch for each of these too, which `pluginkit` doesn't show.
        "com.apple.quicklook.thumbnail": Self(.quickLook, .systemSettings),
        "com.apple.fileprovider-nonui": Self(.fileProviders, .systemSettings),
        "com.apple.fskit.fsmodule": Self(.fileSystems, .systemSettings),
        "com.apple.mediaextension.formatreader": Self(.media, .systemSettings, category: mediaExtensions),
        "com.apple.mediaextension.videodecoder": Self(.media, .systemSettings, category: mediaExtensions),
        "com.apple.mediaextension.rawprocessor": Self(.media, .systemSettings, category: mediaExtensions),
        "com.apple.spotlight.import": Self(.spotlight, .systemSettings),
        "com.apple.spotlight.index": Self(.spotlight, .systemSettings),
        "com.apple.contact.provider.extension": Self(.contacts, .systemSettings),
        "com.apple.live-lookup": Self(.callDirectory, .systemSettings),
        // Turned on and off somewhere else.
        "com.apple.authentication-services-credential-provider-ui": Self(
            .passwords, .autoFillSettings, untagged: .off
        ),
        "com.apple.email.extension": Self(.mail, .mail),
        "com.apple.Safari.extension": Self(.safari, .safari),
        "com.apple.Safari.web-extension": Self(.safari, .safari),
        "com.apple.Safari.content-blocker": Self(.safari, .safari),
        "com.apple.widgetkit-extension": Self(.widgets, .widgetGallery),
        "com.apple.intents-service": Self(.shortcuts, .nowhere),
        "com.apple.intents-ui-service": Self(.shortcuts, .nowhere),
        "com.apple.appintents-extension": Self(.shortcuts, .nowhere),
        // System Settings lists none of these.
        "com.apple.fileprovider-actionsui": Self(.fileProviders, .unlisted),
        "com.apple.networkextension.packet-tunnel": Self(.network, .unlisted),
        "com.apple.networkextension.filter-data": Self(.network, .unlisted),
        "com.apple.usernotifications.service": Self(.notifications, .unlisted),
        "com.apple.usernotifications.content-extension": Self(.notifications, .unlisted),
        "com.apple.message-payload-provider": Self(.messages, .unlisted),
        "com.apple.AudioUnit": Self(.audio, .unlisted),
        "com.apple.AudioUnit-UI": Self(.audio, .unlisted),
        "com.apple.ctk-tokens": Self(.smartCards, .unlisted),
        "com.apple.services": Self(.services, .unlisted),
        "com.apple.AppSSO.idp-extension": Self(.singleSignOn, .unlisted),
    ]

    private static let mediaExtensions = "com.apple.mediaextension-group"
}
