import Core
import CoreFoundation
import Foundation

enum SetupGuideStep: CaseIterable, Equatable {
    case terminal, folder, chrome, github
}

struct SetupGuidePresentation: Equatable {
    enum Value: Equatable {
        case terminal(Terminal)
        case path(String)
        case zoxide
        case extensionContact
        case commandSucceeded
    }

    enum State: Equatable {
        case complete(Value)
        case current
        case pending
    }

    struct Candidate: Equatable {
        let path: String
        let repositoryCount: Int

        static func fromLaunchArguments(_ arguments: [String: Any]) -> Self? {
            guard let path = arguments["setupFolderCandidate"] as? String,
                  let normalized = try? normalizedBaseDirectory(path), normalized == path else { return nil }
            let count: Int?
            switch arguments["setupFolderRepositoryCount"] {
            case let text as String:
                count = Int(text)
            case let number as NSNumber where CFGetTypeID(number) != CFBooleanGetTypeID():
                count = Int(number.stringValue)
            default:
                count = nil
            }
            guard let count, count >= 1 else { return nil }
            return Self(path: path, repositoryCount: count)
        }
    }

    enum FolderCard: Equatable {
        case checking
        case candidate(Candidate)
        case picker
    }

    enum ChromeCard: Equatable {
        case beforeOpening, opened
    }

    let expanded: SetupGuideStep?
    let states: [State]
    let folderCard: FolderCard
    let chromeCard: ChromeCard
    let showsITermPermissionHint: Bool
    let floatsWindow: Bool
    let problems: [SetupWindowProblem]

    var isVisible: Bool { expanded != nil }

    init(
        snapshot: SetupWindowSnapshot,
        pane: SetupWindowPane = .general,
        zoxideHasHistory: Bool? = nil,
        firstToolCheckFinished: Bool = false,
        contact: Date? = nil,
        success: Date? = nil,
        finished: Bool = false,
        reopenedAt: Date? = nil,
        chromeOpened: Bool = false,
        candidate: Candidate? = nil
    ) {
        func counts(_ observation: Date?) -> Bool {
            guard let observation else { return false }
            return reopenedAt.map { observation > $0 } ?? true
        }

        let values: [Value?] = [
            snapshot.isInstalled(snapshot.selectedTerminal) == true ? .terminal(snapshot.selectedTerminal) : nil,
            Self.folderValue(snapshot.baseDirectory, zoxideHasHistory: zoxideHasHistory),
            counts(contact) ? .extensionContact : nil,
            counts(success) ? .commandSucceeded : nil,
        ]
        let steps = SetupGuideStep.allCases
        let firstUnfinished = zip(steps, values).first { $0.1 == nil }?.0
        let completed = reopenedAt == nil ? finished : counts(success)
        let card = pane == .general ? (completed ? nil : firstUnfinished) : nil
        expanded = card
        states = zip(steps, values).map { step, value in
            if step == card { return .current }
            if let value { return .complete(value) }
            return .pending
        }

        if case .unconfigured = snapshot.baseDirectory {
            if zoxideHasHistory == nil {
                folderCard = firstToolCheckFinished ? .picker : .checking
            } else {
                folderCard = candidate.map(FolderCard.candidate) ?? .picker
            }
        } else {
            folderCard = .picker
        }

        chromeCard = chromeOpened ? .opened : .beforeOpening
        floatsWindow = card == .chrome && chromeOpened && !counts(contact)
        switch snapshot.iTermAutomation {
        case .granted?, .denied?:
            showsITermPermissionHint = false
        default:
            showsITermPermissionHint = card == .github && snapshot.selectedTerminal == .iterm
        }

        let ordinaryProblems = SetupWindowPresentationModel.make(from: snapshot).problems
        problems = card == nil ? ordinaryProblems : ordinaryProblems.compactMap {
            Self.guideProblem($0, activation: snapshot.tabActivation)
        }
    }

    static func folderValue(_ directory: SetupWindowBaseDirectoryStatus, zoxideHasHistory: Bool?) -> Value? {
        if case .normalized(let path, directoryExists: true) = directory { return .path(path) }
        return zoxideHasHistory == true ? .zoxide : nil
    }

    private static func guideProblem(
        _ problem: SetupWindowProblem, activation: TabActivation
    ) -> SetupWindowProblem? {
        if problem.openingReasonOrder != nil { return problem }
        switch problem.copy {
        case .selectedTerminalNotInstalled, .cmuxNotInstalled, .extensionFolderMissingAfterRequest,
             .criticalToolUnavailable(name: "zoxide"), .iTermAutomation(.notDetermined):
            return nil
        case .manifestWrongRelayPath, .manifestWrongExtensionID:
            return .init(severity: .error, copy: problem.copy, detail: problem.detail)
        case .rexNotRunning:
            return activation == .background ? problem : nil
        case .rexRemoteControlOff:
            return activation == .foreground ? problem : nil
        default:
            return problem.severity == .error ? problem : nil
        }
    }
}
