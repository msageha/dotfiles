function disablesleep --description "macOS のスリープを無効にする (pmset。sudo が要る)"
    sudo pmset -a disablesleep 1
end
