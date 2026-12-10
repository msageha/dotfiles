function claude-fugu-cyber --wraps claude --description 'Claude Code を Sakana の fugu-cyber (PAYG の鍵) で起動する'
    claude --settings ~/.claude/settings.fugu-cyber.json $argv
end
