import AppKit

/// A small lexical highlighter; strings/comments are matched together so their contents stay protected.
final class CodeHighlighter {
    struct Token { let range: NSRange; let color: NSColor }
    private struct Language {
        let keywords: String
        let types: String
        let hashComments: Bool
        let preprocessor: Bool
    }
    private let theme: EditorTheme

    init(theme: EditorTheme) { self.theme = theme }

    func tokens(in text: String, range: NSRange, language: String) -> [Token] {
        guard let config = configuration(for: language), range.length > 0 else { return [] }
        let quoted = #"\"(?:\\.|[^\"\\])*\"|'(?:\\.|[^'\\])*'|`(?:\\.|[^`\\])*`"#
        let raw = #"R\"(?<delimiter>[^ ()\\\t\r\n]{0,16})\([\s\S]*?\)\k<delimiter>\""#
        let triple = #"\"\"\"[\s\S]*?(?:\"\"\"|$)|'''[\s\S]*?(?:'''|$)"#
        let comments = config.hashComments ? #"#[^\r\n]*"# : #"//[^\r\n]*|/\*[\s\S]*?(?:\*/|$)"#
        let literals = try! NSRegularExpression(
            pattern: "(?<string>" + raw + "|" + triple + "|" + quoted + ")|(?<comment>" + comments + ")"
        )
        let matches = literals.matches(in: text, range: range)
        let protected = matches.map(\.range)
        var tokens = matches.map { match in
            Token(range: match.range,
                  color: match.range(withName: "comment").location == NSNotFound ? theme.green : theme.muted)
        }
        func add(_ pattern: String, color: NSColor) {
            let regex = try! NSRegularExpression(pattern: pattern)
            for match in regex.matches(in: text, range: range)
            where !protected.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) {
                tokens.append(Token(range: match.range, color: color))
            }
        }
        if config.preprocessor { add(#"(?m)^[ \t]*#[ \t]*[A-Za-z_]+"#, color: theme.orange) }
        add(#"(?<!\w)(?:0[xX][0-9a-fA-F]+[uUlL]*|(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?[fFuUlL]*)(?!\w)"#, color: theme.orange)
        if !config.keywords.isEmpty { add("\\b(?:" + config.keywords.replacingOccurrences(of: " ", with: "|") + ")\\b", color: theme.blue) }
        if !config.types.isEmpty { add("\\b(?:" + config.types.replacingOccurrences(of: " ", with: "|") + ")\\b", color: theme.violet) }
        return tokens
    }

    private func configuration(for language: String) -> Language? {
        let common = "break case catch continue default do else false finally for if new null return switch throw true try while"
        switch language.lowercased() {
        case "c", "h", "cpp", "c++", "cxx", "cc", "hpp", "objective-c", "objc":
            return Language(
                keywords: common + " alignas alignof asm auto class const constexpr consteval constinit co_await co_return co_yield decltype delete enum explicit export extern friend goto inline mutable namespace noexcept nullptr operator private protected public register reinterpret_cast sizeof static static_assert static_cast struct template this thread_local typedef typeid typename union using virtual volatile",
                types: "bool char char8_t char16_t char32_t double float int long short signed unsigned void wchar_t size_t string vector",
                hashComments: false, preprocessor: true
            )
        case "swift":
            return Language(keywords: common + " actor as async await class defer enum extension func guard import in init is let nil protocol some static struct throws var weak where", types: "Bool Double Float Int String UInt Void", hashComments: false, preprocessor: true)
        case "kotlin", "kt", "kts":
            return Language(
                keywords: common + " actual as by companion data enum expect fun in infix init inline interface internal is lateinit object open operator out override private protected public reified sealed suspend tailrec typealias val var when",
                types: "Any Boolean Byte Char Double Float Int Long Nothing Short String Unit",
                hashComments: false, preprocessor: false
            )
        case "dart":
            return Language(
                keywords: common + " abstract as async await const covariant dynamic enum export extends extension external factory final get implements import interface is late library mixin of on operator part required set static super this typedef var with yield",
                types: "bool double int num Object String void",
                hashComments: false, preprocessor: false
            )
        case "js", "javascript", "jsx", "ts", "typescript", "tsx", "java", "go", "rust", "rs":
            return Language(keywords: common + " abstract as async await class const export extends fn from function impl import in instanceof interface let package private protected public static struct super type typeof use var void yield", types: "boolean bool byte char double float int number string String", hashComments: false, preprocessor: false)
        case "py", "python", "sh", "shell", "bash", "zsh", "ruby", "rb":
            return Language(keywords: "and as assert async await break case class continue def del do done elif else end except export False finally fi for from global if import in is lambda None nonlocal not or pass raise return then True try while with yield", types: "bool dict float int list set str tuple", hashComments: true, preprocessor: false)
        case "json":
            return Language(keywords: "true false null", types: "", hashComments: false, preprocessor: false)
        default: return nil
        }
    }
}
