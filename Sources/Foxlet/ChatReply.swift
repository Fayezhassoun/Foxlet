import SwiftUI
import FoxletCore

/// Format local text only. Never fetch embeds or open an agent-supplied link.
/// Copy reply always uses the untouched source, including its Markdown.
enum ChatBlock:Equatable {
    case words(AttributedString)
    case code(language:String,text:String)

    static func parse(_ raw:String) -> [ChatBlock] {
        let plain:[ChatBlock] = [.words(AttributedString(raw))]
        guard raw.utf8.count <= 65_536 else { return plain }
        let lines = raw.components(separatedBy:"\n")
        var blocks = [ChatBlock](), body = [String](), language:String?
        func emitText() {
            let text = body.joined(separator:"\n").trimmingCharacters(in:.newlines)
            body = []
            guard !text.isEmpty else { return }
            // Keep explicit URLs, Markdown links and HTML literal and inspectable.
            if text.contains("[") || text.contains("<") || text.contains("](") {
                blocks.append(.words(AttributedString(text))); return
            }
            let display = text.components(separatedBy:"\n").map { line in
                let marks = line.prefix(while:{ $0 == "#" }).count
                if (1...6).contains(marks),line.dropFirst(marks).first == " " {
                    return "**" + line.dropFirst(marks+1) + "**"
                }
                if line.hasPrefix("- ") || line.hasPrefix("* ") { return "•  " + line.dropFirst(2) }
                return line
            }.joined(separator:"\n")
            var rendered = (try? AttributedString(markdown:display,options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace)))
                ?? AttributedString(text)
            rendered.link = nil
            blocks.append(.words(rendered))
        }
        for line in lines {
            guard blocks.count <= 48 else { return plain }
            if let value = language {
                if line.trimmed == "```" {
                    let source = body.joined(separator:"\n")
                    if !source.isEmpty { blocks.append(.code(language:value,text:source)) }
                    language = nil; body = []
                } else { body.append(line) }
            } else if line.hasPrefix("```"),!line.dropFirst(3).contains("`") {
                emitText()
                language = String(line.dropFirst(3).prefix(28)).trimmed
            } else { body.append(line) }
        }
        guard language == nil else { return plain }
        emitText()
        return blocks.isEmpty ? plain : blocks
    }
}

struct ChatReply:View {
    @Environment(Workspace.self) var app
    let blocks:[ChatBlock]
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            ForEach(blocks.indices,id:\.self) { i in
                switch blocks[i] {
                case .words(let text):
                    Text(text).font(.ui(13.5,.regular)).lineSpacing(3)
                        .textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                case .code(let language,let source):
                    VStack(alignment:.leading,spacing:5) {
                        HStack(spacing:5) {
                            Image(systemName:"chevron.left.forwardslash.chevron.right")
                            Text(language.or("Code")).lineLimit(1)
                            Spacer()
                            IconButton("doc.on.doc","Copy code",size:21) {
                                app.copy(source,sensitive:true,message:"Code copied")
                            }
                        }.font(.ui(11,.semibold)).foregroundStyle(Color.subtle)
                        Text(verbatim:source).font(.code(12)).lineSpacing(2)
                            .textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                    }.padding(.horizontal,10).padding(.top,5).padding(.bottom,10)
                        .background(Color.black.opacity(0.38),in:RoundedRectangle(cornerRadius:10))
                }
            }
        }
    }
}
