rex.set("resume.trust.claude.flags.--dangerously-skip-permissions", "keep")
rex.set("resume.trust.claude.flags.--name", "drop")
rex.set("resume.trust.claude.flags.--messaging-socket-path", "drop")

-- The Nix nvim wrapper adds --cmd itself, so the restart drops it.
local editor_flags = { ["--cmd"] = { "drop", values = 1 } }
for _, prog in ipairs({ "nvim", "vim" }) do
  rex.set("resume.trust." .. prog, { command = { prog }, flags = editor_flags, detect = true })
  rex.set("resume.trust." .. prog .. "-file", { command = { prog, rex.match.any }, flags = editor_flags, detect = true })
end

rex.set("resume.trust.k9s", {
  command = { "k9s" },
  flags = {
    ["-n"] = { "keep", values = 1 },
    ["--namespace"] = { "keep", values = 1 },
    ["--context"] = { "keep", values = 1 },
    ["-c"] = { "keep", values = 1 },
    ["--command"] = { "keep", values = 1 },
    ["-A"] = "keep",
    ["--all-namespaces"] = "keep",
    ["--readonly"] = "keep",
  },
  detect = true,
})
