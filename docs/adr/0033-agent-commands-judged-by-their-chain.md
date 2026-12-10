# 0033 An agent's command is judged by what came before it

**Context.** Each event in an agent's session was judged alone. An agent starts shells, compilers and downloads all day,
so a program's name says little. What matters is the order: a file downloaded by one command and run by the next, or a
key read and then a connection. Stories joins steps within one process tree, and each agent command is a tree of its own.

**Decision.**

1. **A session remembers its chain** (`AgentChain`): which command each process belongs to, which files were downloaded
   or compiled, and what each command read that is secret. Pure, bounded and in memory only.
2. **Three things it can say**, kept on the event so the list, the trace and the graph agree:
   - *Downloaded x with curl, then ran it.* Across commands, and through a shell's `>` and an unpacked archive.
   - *Read SSH keys, then connected to y.* The same command within 10 minutes, or another one given the file the secret
     was copied to. It is the read's own line that gets worse, not a second one.
   - *Ran a program it built itself in a temporary folder.* One line however many programs.
3. **An ordinary command isn't flagged for being a command.** What Hostwatch warned of before still shows: sensitive
   reads, programs in temporary folders, unusual ports, threat lists, writes outside the project. The chain says more
   about a warning and groups it. It never takes one away, as an agent tricked by a web page builds and runs things too.
4. **A tool counts by its name only from where tools are installed.** Anyone can name a file in `/tmp` `clang`.
5. **What you marked Safe or Fine stays quiet**, and neither the agent's own reads nor its own connections start a chain:
   its line to its AI service is always open.
6. **Stories keeps the rest:** hidden and piped commands, persistence, new places a secret goes to.

**Consequences.** A connection after a read is a fact, not proof that the secret left, and the words say only that. A
file renamed after its download is lost, as the collector doesn't report renames. So is one written where you don't
watch, unless the command line names it. After a restart the chain starts empty. Time Travel works it out again from the
recorded events. A command line is kept to 400 characters, so a name after that isn't seen.
