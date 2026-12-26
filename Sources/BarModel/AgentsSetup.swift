// Where Developer and agents keeps its things, and the scripts it writes there (docs/widgets/agents.md). The first rule of
// the scripts: whatever goes wrong, they say nothing and exit 0, so Claude Code asks in its own window as always. Pure.

import Foundation

public struct AgentPaths: Equatable, Sendable {
    public var home: String

    public init(home: String) { self.home = home }

    public var folder: String { home + "/Library/Application Support/Meniscus/agents" }
    public var socket: String { folder + "/bridge.sock" }
    public var hook: String { folder + "/hook.sh" }
    public var statusline: String { folder + "/statusline.sh" }
    /// The status line's command that was there before ours.
    public var previous: String { folder + "/previous-statusline" }
    public var backup: String { folder + "/settings.backup.json" }
    public var zsh: String { folder + "/long-commands.zsh" }
    public var claude: String { home + "/.claude" }
    public var settings: String { claude + "/settings.json" }
    /// Not ours: a mod of Claude Code's may keep how much is used there. Sessions outside a terminal, as in Claude's own app,
    /// run no status line.
    public var usage: String { claude + "/state/rate-limits.json" }
    public var derivedData: String { home + "/Library/Developer/Xcode/DerivedData" }

    /// For the person's `.zshrc`. It does nothing once the file is gone.
    public var sourceLine: String {
        let file = "\"$HOME/Library/Application Support/Meniscus/agents/long-commands.zsh\""
        return "[[ -r \(file) ]] && source \(file)"
    }
}

public enum AgentScripts {
    public static let allow = #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}"#
    public static let deny = #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"The person denied this in Meniscus."}}}"#
    public static let ping = #"{"meniscus":"ping"}"#
    public static let pong = "ok"

    public static func quoted(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: #"'\''"#) + "'" }

    /// `|| true`: were the script gone, nothing Claude Code does would be held up or told of an error.
    public static func askCommand(_ paths: AgentPaths) -> String { "/bin/sh \(quoted(paths.hook)) ask 2>/dev/null || true" }
    public static func tellCommand(_ paths: AgentPaths) -> String { "/bin/sh \(quoted(paths.hook)) tell 2>/dev/null || true" }
    public static func statusCommand(_ paths: AgentPaths) -> String { "/bin/sh \(quoted(paths.statusline))" }

    public static func hook(_ paths: AgentPaths) -> String {
        """
        #!/bin/sh
        # Written by Meniscus, and run by Claude Code's hooks. Whatever goes wrong, it prints nothing and exits 0,
        # so that Claude Code asks in its own window as always.
        sock=\(quoted(paths.socket))
        [ -S "$sock" ] || exit 0
        if [ "$1" = ask ]; then
            # A Meniscus that hangs is found out in a second, before anything waits for it.
            [ "$(printf '%s' \(quoted(ping)) | /usr/bin/nc -U -w 1 "$sock" 2>/dev/null)" = \(quoted(pong)) ] || exit 0
            reply=$(/usr/bin/nc -U -w 600 "$sock" 2>/dev/null) || exit 0
            # Only these two answers are passed on, to the letter.
            case $reply in
                \(quoted(allow))) printf '%s\\n' "$reply" ;;
                \(quoted(deny))) printf '%s\\n' "$reply" ;;
            esac
        else
            /usr/bin/nc -U -w 1 "$sock" >/dev/null 2>&1
        fi
        exit 0

        """
    }

    public static func statusline(_ paths: AgentPaths) -> String {
        """
        #!/bin/sh
        # Written by Meniscus: it tells Meniscus how much of Claude is used, then runs the status line that was there before.
        input=$(cat; printf x)
        input=${input%x}
        sock=\(quoted(paths.socket))
        previous=\(quoted(paths.previous))
        # Nothing of it holds on to the output, which Claude Code waits for.
        { [ -S "$sock" ] && printf '%s' "$input" | /usr/bin/nc -U -w 1 "$sock"; } >/dev/null 2>&1 &
        # The second time round, a command that runs this script is not run again.
        if [ -s "$previous" ] && [ -z "$MENISCUS_STATUSLINE" ]; then
            printf '%s' "$input" | MENISCUS_STATUSLINE=1 /bin/sh -c "$(cat "$previous")"
        else
            echo 'Claude Code'
        fi

        """
    }

    /// Tells of commands that took 10 seconds or longer: the program, its subcommand, how long and how it ended.
    public static func zsh(_ paths: AgentPaths) -> String {
        """
        # Written by Meniscus. It tells the widget about commands that took 10 seconds or longer: the program's name and
        # its subcommand, never the arguments.
        if [[ -o interactive ]] && zmodload zsh/datetime 2>/dev/null; then
            autoload -Uz add-zsh-hook

            _meniscus_preexec() {
                # A line kept out of the history, as with a space before it, is not told of either.
                _meniscus_line=$1
                _meniscus_start=$EPOCHSECONDS
            }

            _meniscus_precmd() {
                local code=$?
                emulate -L zsh
                [[ -n $_meniscus_start ]] || return 0
                local took=$(( EPOCHSECONDS - _meniscus_start )) line=$_meniscus_line
                unset _meniscus_start _meniscus_line
                local sock=\(quoted(paths.socket))
                (( took >= 10 )) && [[ -S $sock ]] || return 0
                local -a words
                words=(${(z)line})
                while [[ $words[1] == (sudo|env|time|nice|nohup|command|noglob|caffeinate) || $words[1] == [A-Za-z_]*=* ]]; do shift words; done
                local program=${words[1]:t} word=$words[2]
                [[ $program =~ '^[A-Za-z0-9_.+-]{1,30}$' ]] || return 0
                # What stays open for as long as it is used says nothing by taking long.
                [[ $program == (vi|vim|nvim|nano|emacs|less|more|man|top|htop|ssh|claude|codex|tmux|screen|zsh|bash|sh|fg) ]] && return 0
                [[ $program == (\(CommandLabel.subcommands.sorted().joined(separator: "|"))) && $word =~ '^[a-z][a-z-]{0,15}$' ]] || word=''
                (printf '{"meniscus":"command","program":"%s","word":"%s","seconds":%d,"status":%d}' "$program" "$word" $took $code |
                    /usr/bin/nc -U -w 1 "$sock" >/dev/null 2>&1 &)
                return 0
            }

            add-zsh-hook preexec _meniscus_preexec
            add-zsh-hook precmd _meniscus_precmd
        fi

        """
    }
}
