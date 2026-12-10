function claude-fugu --wraps claude --description 'Claude Code を Sakana の fugu で起動する'
    # --model fugu-cyber のときだけ PAYG の鍵の設定を読む。鍵はプロセスごとに 1 つなので、
    # 起動後に /model で fugu-cyber と他のモデルを行き来しても鍵は切り替わらない
    set -l settings ~/.claude/settings.fugu.json
    set -l model
    set -l prev
    # プロンプトの文字列に含まれる "--model fugu-cyber" で切り替えないよう、引数の境界で --model の値を見る
    for arg in $argv
        test "$arg" = --; and break
        if test "$prev" = --model
            set model $arg
        else if string match -q -- '--model=*' $arg
            set model (string replace -- --model= '' $arg)
        end
        set prev $arg
    end
    if string match -q -- 'fugu-cyber*' "$model"
        set settings ~/.claude/settings.fugu-cyber.json
    end
    claude --settings $settings $argv
end
