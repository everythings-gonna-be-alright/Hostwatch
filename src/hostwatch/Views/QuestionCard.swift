import AppKit
import SwiftUI

// The parts every question window shares (network connection, program launch, protected file), so the three read as
// one family: a split card, the facts at the left (the kind, the program and what it wants, who started it) and the
// judgement at the right (what the AI thinks, then the four answers), washed in the AI's verdict colour.

/// How big a question is: wide and low, so a long launch chain and Claude's advice sit side by side, not stacked past
/// the screen.
enum QuestionCard {
    static let width: CGFloat = 800
    /// The judgement at the right: room for the answers as two columns and Claude's advice beside the facts.
    static let paneWidth: CGFloat = 330

    /// As tall as the screen allows, with the glass's room and a margin. Taller (Claude's advice, a long launch chain),
    /// the middle scrolls (`QuestionMiddle`): a card that grew past the screen hid its own answers.
    @MainActor static var maxHeight: CGFloat {
        max(360, QuestionPanel.screen().height - 2 * DS.floatingRoom - 2 * DS.Space.xl)
    }
}

/// The middle of a question (the AI's view, Claude's advice, who started it): as it is when the card fits the screen,
/// scrolling between the fixed top and the answers when it doesn't.
struct QuestionMiddle<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            VStack(alignment: .leading, spacing: 12) { content }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) { content }.padding(.trailing, DS.Space.s)
            }
        }
    }
}

/// The verdict colour the judgement pane is washed in, set by what the AI concluded (`AIConclusion`, Claude's card).
/// A preference, so the pane follows Claude's answer as it streams in without the card observing it.
struct QuestionTint: PreferenceKey {
    static var defaultValue: Color? { nil }
    static func reduce(value: inout Color?, nextValue: () -> Color?) { value = value ?? nextValue() }
}

/// A question as one split card. Left: the kind and the time, the program with what it wants, then the facts. Right:
/// the judgement over the answers, which sit at the bottom whatever the height, in the same place on every question.
struct QuestionSplit<Time: View, Detail: View, Facts: View, Judgement: View, Answers: View>: View {
    let kind: EventKind
    let kindTitle: String
    /// What this kind of question is about, in one plain line under the kind.
    var kindNote = ""
    let icon: NSImage
    let title: String
    /// The one thing asked about, labelled: "Connects to  gmail.com:443", "Runs  …", "Opens  …".
    var subject: (label: String, text: String)?
    @ViewBuilder var time: Time
    @ViewBuilder var detail: Detail
    @ViewBuilder var facts: Facts
    @ViewBuilder var judgement: Judgement
    @ViewBuilder var answers: Answers

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: DS.Space.s) {
                    QuestionKindHeader(kind: kind, title: kindTitle, note: kindNote)
                    Spacer(minLength: DS.Space.s)
                    time
                }
                HStack(alignment: .top, spacing: 14) {
                    QuestionIcon(icon: icon, kind: kind)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.title2.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                        detail
                    }
                    Spacer(minLength: 0)
                }
                if let subject { QuestionSubject(kind: kind, label: subject.label, text: subject.text) }
                QuestionMiddle { facts }
            }
            .padding(.horizontal, 22).padding(.top, 18).padding(.bottom, 22)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // The kind at a glance, before a word is read: its colour down the edge and faintly over the top.
            .background(alignment: .top) {
                LinearGradient(colors: [kind.color.opacity(0.10), kind.color.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 140).allowsHitTesting(false)
            }
            .overlay(alignment: .leading) { Rectangle().fill(kind.color).frame(width: 4).accessibilityHidden(true) }
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                QuestionMiddle { judgement }
                Spacer(minLength: 0)
                answers
            }
            .padding(.horizontal, DS.Space.xl).padding(.top, 18).padding(.bottom, DS.Space.xl)
            .frame(width: QuestionCard.paneWidth)
            .frame(maxHeight: .infinity, alignment: .top)
            .backgroundPreferenceValue(QuestionTint.self) { tint in
                LinearGradient(colors: [(tint ?? .primary).opacity(tint == nil ? 0.05 : 0.15),
                                        (tint ?? .primary).opacity(tint == nil ? 0.02 : 0.04)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .frame(width: QuestionCard.width)
        .frame(maxHeight: QuestionCard.maxHeight)
    }
}

/// The kind first, large enough to tell a connection from a launch or a file at a glance: a filled tile in its colour,
/// its name, and what such a question is about. A small chip alone left the three looking the same.
struct QuestionKindHeader: View {
    let kind: EventKind
    let title: String
    var note = ""

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: kind.symbol)
                .font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(kind.color.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.headline).foregroundStyle(kind.color)
                if !note.isEmpty { Text(note).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The one thing asked about, on its own labelled line: where it connects, what it runs, which file it opens.
struct QuestionSubject: View {
    let kind: EventKind
    let label: String
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.m) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(kind.color).frame(width: 78, alignment: .leading)
            Text(text).font(DS.Face.data).foregroundStyle(.primary)
                .lineLimit(3).truncationMode(.middle).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, DS.Space.m).padding(.vertical, DS.Space.s)
        .background(RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous).fill(kind.color.opacity(0.08)))
    }
}

/// The program's icon with the kind's symbol on its corner.
struct QuestionIcon: View {
    let icon: NSImage
    let kind: EventKind
    var size: CGFloat = 52

    var body: some View {
        Image(nsImage: icon).resizable().frame(width: size, height: size)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: kind.symbol)
                    .font(.system(size: size * 0.2, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: size * 0.42, height: size * 0.42)
                    .background(kind.color.gradient, in: Circle())
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    .offset(x: 4, y: 4)
            }
            .accessibilityHidden(true)
    }
}

/// One fact under the question: "Asked because  new connection, not decided yet".
struct QuestionFact: View {
    let title: String
    let text: String

    var body: some View {
        Text("\(Text(title).font(.callout.weight(.semibold)).foregroundStyle(.secondary))  \(Text(text).font(.callout))")
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The four answers in two groups side by side, with a line between: block on the left, allow on the right, each
/// with once over always. The sides look the same, told apart by place and words alone (symbols crowded them, and
/// red would steer you: it reads as the dangerous choice, when blocking is the safe one). Both Always buttons are the
/// stronger ones, as they decide for good, and alike, so neither side is suggested. Return answers Allow Once, never
/// an Always, so a reflex keypress decides nothing for good.
struct QuestionAnswers: View {
    let alwaysBlock: () -> Void
    let blockOnce: () -> Void
    let allowOnce: () -> Void
    let alwaysAllow: () -> Void
    var blockOnceIsCancel = false
    var help: (alwaysBlock: String, blockOnce: String, allowOnce: String, alwaysAllow: String)
    /// A word under Always Allow when it covers far more than this, or can't be offered (`AnswerScope`).
    var scope: AnswerScope.Lines? = nil
    /// A file question's folders, nearest first: Always Allow in Folder allows the program in the one you pick.
    var folders: [String] = []
    var allowFolder: (String) -> Void = { _ in }
    /// You allowed this pattern once already: the once answer lasts until Hostwatch quits (`SessionAllow`).
    var forSession = false

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 8) {
                Button(action: blockOnce) { Text("Block Once").frame(maxWidth: .infinity) }
                    .keyboardShortcut(blockOnceIsCancel ? .cancelAction : nil)
                    .help(help.blockOnce)
                Button(action: alwaysBlock) { Text("Always Block").frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent)
                    .help(help.alwaysBlock)
            }
            Divider()
            VStack(spacing: 8) {
                Button(action: allowOnce) { Text(forSession ? "Allow for This Session" : "Allow Once").frame(maxWidth: .infinity) }
                    .keyboardShortcut(.defaultAction)
                    .help(forSession ? Self.sessionHelp : help.allowOnce)
                Button(action: alwaysAllow) { Text("Always Allow").frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent)
                    .disabled(scope?.allowOffered == false)
                    .help(scope?.allowOffered == false ? AnswerScope.unknownAllow : help.alwaysAllow)
                if !folders.isEmpty { folderMenu }
                if let scope, let note = scope.allow {
                    // Wider than this destination: the one fact that must not read as fine print.
                    caption(scope.allowIsWide ? Text("\(Image(systemName: "exclamationmark.triangle.fill")) \(note)") : Text(note),
                            warn: scope.allowIsWide)
                }
            }
        }
        .buttonStyle(.glass)
        .fixedSize(horizontal: false, vertical: true)
        .controlSize(.large)
    }

    /// Every file in a folder, not only this one: the folder named in full, as it is what you decide.
    private var folderMenu: some View {
        Menu {
            ForEach(folders, id: \.self) { folder in
                Button(AccessRules.display(folder)) { allowFolder(folder) }
            }
        } label: {
            Text("Always Allow in Folder").frame(maxWidth: .infinity)
        }
        .menuStyle(.button)
        .help("Let it go on, and allow this program every file in the folder you pick, for good")
        .accessibilityLabel("Always Allow in Folder")
    }

    static let sessionHelp = "You allowed it once already. Let it go on without asking until Hostwatch quits"

    private func caption(_ text: Text, warn: Bool = false) -> some View {
        text.font(.callout).foregroundStyle(warn ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity).fixedSize(horizontal: false, vertical: true)
    }
}
