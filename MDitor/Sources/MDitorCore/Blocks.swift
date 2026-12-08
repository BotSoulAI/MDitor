import Foundation

/// 块级 Markdown 结构
public enum Block: Equatable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case code(language: String?, text: String)
    case quote(String)
    case unorderedList([String])
    case orderedList([String])
    case taskList([TaskItem])
    case table(header: [String], rows: [[String]])
    case divider
}

public struct TaskItem: Equatable {
    public let checked: Bool
    public let text: String

    public init(checked: Bool, text: String) {
        self.checked = checked
        self.text = text
    }
}

/// 把 Markdown 文本解析为块级结构（无外部依赖，纯 Foundation）
public enum MarkdownParser {
    public static func parse(_ markdown: String) -> [Block] {
        let lines = markdown.components(separatedBy: "\n")
        var blocks: [Block] = []
        var i = 0
        let n = lines.count

        func trim(_ s: String) -> String {
            s.trimmingCharacters(in: .whitespaces)
        }

        while i < n {
            let raw = lines[i]
            let line = trim(raw)

            if line.isEmpty {
                i += 1
                continue
            }

            // 围栏代码块（记录实际围栏字符与长度，闭合行需至少同等长度且无尾随内容）
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                let fenceChar: Character = line.hasPrefix("```") ? "`" : "~"
                let fenceLen = line.prefix(while: { $0 == fenceChar }).count
                let lang = line.dropFirst(fenceLen).trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                i += 1
                while i < n {
                    let trimmed = trim(lines[i])
                    if trimmed.first == fenceChar {
                        let closeLen = trimmed.prefix(while: { $0 == fenceChar }).count
                        if closeLen >= fenceLen && trimmed.dropFirst(closeLen).trimmingCharacters(in: .whitespaces).isEmpty {
                            break
                        }
                    }
                    code.append(lines[i])
                    i += 1
                }
                i += 1 // 跳过闭合围栏（或到末尾）
                blocks.append(.code(language: lang.isEmpty ? nil : lang, text: code.joined(separator: "\n")))
                continue
            }

            // 标题（# 后必须为空格、制表符或行尾，避免误判 #tag / #include）
            if let (level, content) = parseHeading(raw) {
                blocks.append(.heading(level: level, text: content))
                i += 1
                continue
            }

            // 分隔线
            if line == "---" || line == "***" || line == "___" {
                blocks.append(.divider)
                i += 1
                continue
            }

            // 引用
            if raw.hasPrefix(">") {
                var quote: [String] = []
                while i < n && lines[i].hasPrefix(">") {
                    quote.append(trim(String(lines[i].dropFirst())))
                    i += 1
                }
                blocks.append(.quote(quote.joined(separator: "\n")))
                continue
            }

            // 无序列表 / 任务清单（支持混排：类型切换时自动分段，避免丢失普通列表项）
            if isBullet(line) {
                var items: [String] = []
                var tasks: [TaskItem] = []

                func flushLists() {
                    if !items.isEmpty {
                        blocks.append(.unorderedList(items))
                        items.removeAll()
                    }
                    if !tasks.isEmpty {
                        blocks.append(.taskList(tasks))
                        tasks.removeAll()
                    }
                }

                while i < n {
                    let t = trim(lines[i])
                    guard isBullet(t) else { break }
                    let content = String(t.dropFirst(2))
                    if content.hasPrefix("[ ] ") {
                        if !items.isEmpty { flushLists() }
                        tasks.append(TaskItem(checked: false, text: String(content.dropFirst(4))))
                    } else if content.hasPrefix("[x] ") || content.hasPrefix("[X] ") {
                        if !items.isEmpty { flushLists() }
                        tasks.append(TaskItem(checked: true, text: String(content.dropFirst(4))))
                    } else {
                        if !tasks.isEmpty { flushLists() }
                        items.append(content)
                    }
                    i += 1
                }
                flushLists()
                continue
            }

            // 有序列表
            if isOrderedStart(line) {
                var items: [String] = []
                while i < n {
                    let t = trim(lines[i])
                    guard isOrderedStart(t) else { break }
                    items.append(orderedContent(t))
                    i += 1
                }
                blocks.append(.orderedList(items))
                continue
            }

            // 表格（需要下一行是合法分隔行）
            if line.hasPrefix("|") && i + 1 < n && isTableSeparator(lines[i + 1]) {
                let header = parseRow(line)
                i += 2
                var rows: [[String]] = []
                while i < n {
                    let t = trim(lines[i])
                    guard t.hasPrefix("|") else { break }
                    rows.append(parseRow(t))
                    i += 1
                }
                blocks.append(.table(header: header, rows: rows))
                continue
            }

            // 段落
            var para: [String] = [raw]
            i += 1
            while i < n {
                let t = lines[i]
                let tt = trim(t)
                if tt.isEmpty { break }
                if tt.hasPrefix("```") || tt.hasPrefix("~~~") { break }
                if parseHeading(t) != nil { break }
                if t.hasPrefix(">") { break }
                if isBullet(tt) || isOrderedStart(tt) { break }
                if tt == "---" || tt == "***" || tt == "___" { break }
                if tt.hasPrefix("|") && i + 1 < n && isTableSeparator(trim(lines[i + 1])) { break }
                para.append(t)
                i += 1
            }
            blocks.append(.paragraph(para.joined(separator: "\n")))
        }
        return blocks
    }

    private static func parseHeading(_ raw: String) -> (Int, String)? {
        guard raw.hasPrefix("#") else { return nil }
        let hashCount = raw.prefix(while: { $0 == "#" }).count
        guard hashCount >= 1 && hashCount <= 6 else { return nil }
        let rest = raw.dropFirst(hashCount)
        guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return nil }
        return (hashCount, rest.trimmingCharacters(in: .whitespaces))
    }

    private static func isBullet(_ s: String) -> Bool {
        s.hasPrefix("- ") || s.hasPrefix("* ") || s.hasPrefix("+ ")
    }

    private static func isOrderedStart(_ s: String) -> Bool {
        guard let dot = s.firstIndex(of: ".") else { return false }
        if dot == s.startIndex { return false }
        let num = s[s.startIndex..<dot]
        guard !num.isEmpty, num.allSatisfy({ $0.isNumber }) else { return false }
        let after = s[s.index(after: dot)...]
        return after.hasPrefix(" ")
    }

    private static func orderedContent(_ s: String) -> String {
        guard let dot = s.firstIndex(of: ".") else { return s }
        return String(s[s.index(after: dot)...]).trimmingCharacters(in: .whitespaces)
    }

    private static func isTableSeparator(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard t.contains("|"), t.contains("-") else { return false }
        let allowed = CharacterSet(charactersIn: "|:- ")
        guard t.rangeOfCharacter(from: allowed.inverted) == nil else { return false }
        let cells = parseRow(t)
        return !cells.isEmpty && cells.allSatisfy { !$0.isEmpty && $0.contains("-") }
    }

    private static func parseRow(_ s: String) -> [String] {
        var t = s.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") && !t.hasSuffix("\\|") { t.removeLast() }
        var cells: [String] = []
        var current = ""
        var inCode = false
        let chars = Array(t)
        var idx = 0
        while idx < chars.count {
            let c = chars[idx]
            if !inCode && c == "\\" && idx + 1 < chars.count && chars[idx + 1] == "|" {
                current.append("|")
                idx += 2
                continue
            }
            if c == "`" {
                inCode.toggle()
                current.append(c)
                idx += 1
                continue
            }
            if c == "|" && !inCode {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
                idx += 1
                continue
            }
            current.append(c)
            idx += 1
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }
}
