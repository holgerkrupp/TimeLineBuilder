/// The semantics of an edge. This is the crucial distinction the git ASCII renderer could not make:
/// the layout and styling treat each kind differently.
public enum EdgeKind: Sendable, Hashable {
    /// The same branch continuing to its next node. Continuation edges define *branch chains*, which
    /// in turn drive lane allocation — a node inherits the lane of its continuation predecessor.
    case continuation

    /// A new branch splitting off from a node on another branch. The parent branch continues.
    case branch

    /// A branch ending by merging into a node on another branch. Only the merged-in branch terminates.
    case merge

    /// A cross-branch *influence* (people, companies, ideas, mechanics moving between series).
    /// Crucially, a flow does **not** terminate either endpoint's branch — both keep going.
    case flow

    /// Whether this kind participates in branch-chain formation (and therefore lane inheritance).
    /// Only continuations link two nodes onto the same lane.
    public var formsContinuation: Bool {
        self == .continuation
    }
}
