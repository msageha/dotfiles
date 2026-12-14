function enablesleep --description "macOS のスリープを有効に戻す (pmset。sudo が要る)"
    sudo pmset -a disablesleep 0
end
