import Foundation

/// Which versions of `hc` Kelpie was built and checked against (docs/findings.md).
/// Another version may work just as well; Kelpie only says that nobody looked.
public enum HcVersion {
    public static let tested: Set<String> = ["0.1.22", "0.1.23"]

    /// The tested versions for a sentence: "0.1.22, 0.1.23".
    public static var testedList: String {
        tested.sorted { $0.compare($1, options: .numeric) == .orderedAscending }.joined(separator: ", ")
    }

    public static func isTested(_ version: String) -> Bool {
        tested.contains(version)
    }

    /// The version in what `hc --version` prints ("hc 0.1.22"): the first word of the
    /// first line that starts with a digit. Nil when there is none.
    public static func parse(_ output: String) -> String? {
        guard let line = output.split(whereSeparator: \.isNewline).first else { return nil }
        return line.split(separator: " ").first { $0.first?.isNumber == true }.map(String.init)
    }
}
