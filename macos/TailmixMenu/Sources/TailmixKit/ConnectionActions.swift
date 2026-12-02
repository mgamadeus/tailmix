import Foundation

/// One action of a connection's menu: its title and the grey line below it.
/// The line says what a click does or, for a switch, what is in effect;
/// where a click does nothing, it says why. The app builds a connection's
/// menu from `ProfileRow.actions`, so an action without a line cannot be
/// shown.
public struct ConnectionAction: Equatable {
    public enum Kind: Equatable, CaseIterable {
        /// "Turn On" or "Turn Off".
        case toggle
        /// The actions of a connection whose routes follow the network
        /// location: use or skip the routes now, this network is home,
        /// forget this network, return to automatic.
        case overrideRoutes, markHome, forgetHome, clearOverride
        case useRoutes, useNames, lookUpEverything, allTraffic
        case signInAgain, signOut
        case rename, remove
    }

    /// Actions of one group stand together in the menu.
    public enum Group: Equatable {
        case power, location, use, signIn, manage
    }

    public var kind: Kind
    public var title: String
    /// The grey line below the title.
    public var detail: String
    public var isEnabled: Bool
    /// The checkmark; nil for an action that has none.
    public var isOn: Bool?

    public init(_ kind: Kind, _ title: String, _ detail: String, isEnabled: Bool, isOn: Bool? = nil) {
        self.kind = kind
        self.title = title
        self.detail = detail
        self.isEnabled = isEnabled
        self.isOn = isOn
    }

    public var group: Group {
        switch kind {
        case .toggle: return .power
        case .overrideRoutes, .markHome, .forgetHome, .clearOverride: return .location
        case .useRoutes, .useNames, .lookUpEverything, .allTraffic: return .use
        case .signInAgain, .signOut: return .signIn
        case .rename, .remove: return .manage
        }
    }
}

extension ProfileRow {
    /// Everything this connection's menu offers to do, in the menu's order.
    /// tailmixd changes a connection only while tailmix is turned on, so
    /// with tailmix off every action is greyed out; the menu says that once,
    /// at its top, and the lines go on saying what each action does.
    public var actions: [ConnectionAction] {
        let canChange = isActionable
        var actions = [isOn
            ? ConnectionAction(.toggle, "Turn Off", isTailscale
                ? "Disconnects this tailnet. You stay signed in"
                : "Disconnects this tailnet. Its settings stay", isEnabled: canChange)
            : ConnectionAction(.toggle, "Turn On", isTailscale
                ? "Connects this tailnet. Opens the sign-in page if it is not signed in"
                : "Connects this tailnet", isEnabled: canChange)]

        if let location {
            // An override holds until the location changes between home
            // and away. Location only ever switches off what the two
            // switches below have on.
            if let title = location.overrideTitle, let routes = location.overrideRoutes {
                actions.append(ConnectionAction(.overrideRoutes, title, routes == "on"
                    ? "Ignores the location until it changes: its routes and names are used as set below"
                    : "Ignores the location until it changes: its routes and names stay unused", isEnabled: canChange))
            }
            if let title = location.markTitle {
                actions.append(ConnectionAction(
                    .markHome, title, "Remembers this network as home. At home, its routes and names are not used",
                    isEnabled: canChange))
            }
            if let title = location.forgetTitle {
                actions.append(ConnectionAction(
                    .forgetHome, title, "This network is no longer home, so its routes and names are used here",
                    isEnabled: canChange))
            }
            if let title = location.clearOverrideTitle {
                actions.append(ConnectionAction(
                    .clearOverride, title, "Ends the override: home or away decides again whether routes and names are used",
                    isEnabled: canChange))
            }
        }

        actions.append(ConnectionAction(
            .useRoutes, "Use This Tailnet’s Routes", "Reach the networks behind its devices",
            isEnabled: canChange, isOn: usesRoutes))
        actions.append(ConnectionAction(
            .useNames, "Use This Tailnet’s Names", "Its device names resolve on this Mac",
            isEnabled: canChange, isOn: usesDNS))
        // These two say what is in effect, or why they cannot be used.
        actions.append(ConnectionAction(
            .lookUpEverything, "Look Up Everything Through This Tailnet", lookUpEverything.detail,
            isEnabled: canChange && lookUpEverything.isEnabled, isOn: lookUpEverything.isOn))
        actions.append(ConnectionAction(
            .allTraffic, "Send All Traffic Through This Tailnet", allTraffic.detail,
            isEnabled: canChange && allTraffic.isEnabled, isOn: allTraffic.isOn))

        if isTailscale {
            // The service signs in and out only a connection that is on.
            let whyNot = isOn ? nil : "Turn this connection on to use this"
            actions.append(ConnectionAction(
                .signInAgain, "Sign In Again…",
                whyNot ?? "Opens the sign-in page again, to renew the sign-in or use another account",
                isEnabled: canChange && isOn))
            actions.append(ConnectionAction(
                .signOut, "Sign Out…", whyNot ?? "Ends your sign-in. The connection stays in this list",
                isEnabled: canChange && isOn))
        }

        actions.append(ConnectionAction(.rename, "Rename…", isTailscale
            ? "Changes the name shown here. Sign-in and settings stay"
            : "Changes the name shown here. Its settings stay", isEnabled: canChange))
        actions.append(ConnectionAction(.remove, "Remove…", isTailscale
            ? "Takes it off this list. The sign-in stays on this Mac; sign out first to forget it"
            : "Takes it off this list. Its settings stay on this Mac", isEnabled: canChange))
        return actions
    }
}
