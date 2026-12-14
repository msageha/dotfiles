function claude-fugu --wraps claude --description 'Claude Code を Sakana の fugu で起動する'
    claude --settings ~/.claude/settings.fugu.json $argv
end
