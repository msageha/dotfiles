def secret_file:
  . as $path
  | ($path | split("/") | last) as $name
  | any(env.SECRET_PATHS // "" | split("\n")[]; . == $path)
    or ($name | test("[.](template|example|sample)$"; "i") | not)
      and (($path | test("(^|/)([.](ssh|aws|kube|docker)|secrets?)/"; "i"))
        or ($name | test("^(" + ([
            ".*[.]env([.].*)?", "[.]env.*",
            "[.](npmrc|netrc|pypirc|pgpass|git-credentials)", "_netrc", "auth[.]json", "pip[.](conf|ini)", "uv[.]toml",
            "id_(rsa|ed25519|ecdsa|dsa)",
            ".*[.](pem|key|p8|p12|pfx|jks|keystore|tfvars|tfstate)([.].*)?",
            ".*(credential|secret|password)([^.]*|.*[.](json|ya?ml|toml|ini|conf|cfg|txt|env))"
          ] | join("|")) + ")$"; "i")));
def mask_secret_files:
  walk(
    if type == "object" and (.path? | type) == "string" and (.path | secret_file)
    then (.. | select(type == "object" and has("body")) | .body) |= "(secret file)"
    else . end
  );
