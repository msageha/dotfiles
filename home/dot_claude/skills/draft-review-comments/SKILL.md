---
name: draft-review-comments
description: "Writes, checks, shortens and updates the user's own draft (pending) review comments on a GitHub PR, and judges whether the PR can be approved with the comments that remain. Use for any request about draft or review comments the user is about to send (「指摘を PR にコメントして」「ドラフトコメントを確認して」「短く端的で分かりやすくして」「コメントする必要のないものは消して」), also when it follows a review in the same session. To find the problems in a change, use review or improve-pr; to handle review comments the PR has received, use gh-address-comments where available."
argument-hint: "[PR number / URL]"
---

# レビューコメントの下書き

GitHub の PR に、ユーザーの名前で作成者へ届くコメントを書く。頼まれた最初の回から、そのまま送れる質にする。出す価値の判定と裏取りを、文面より先に行う。文面だけを磨くと、要らない指摘と誤った断定が残り、ユーザーが同じ見直しを何度も頼むことになるため。

## 依頼の読み方

- 「ドラフトコメント」「下書き」は GitHub の pending review を指す。「コメントして」「載せて」「直して」「ドラフトで返信して」は、pending review を作る・更新するところまでの依頼なので、チャットに文案を出すだけで終えない。submit は、「送信して」「submit して」のように送信を頼まれたときだけ行う (「ドラフトコメントとして送信して」は、pending に置くまでの依頼)。
- 何を指摘するかも任された依頼で、その PR をこの session でまだ精査していなければ、先に improve-pr skill の SKILL.md (`../improve-pr/SKILL.md`) をファイルとして読み、評価モードで所見を出してから 1 に進む。
- pending review はほかの人に見えず、本文を控えれば元に戻せるので、下書きの修正・追加・削除に確認を挟まない。前の session から残る下書きも、自分が書いたものとして扱う (API ではどれもユーザーの名前で並び、書き手を見分けられない)。代わりに、変えた点と、消したコメントの本文・理由を報告する。
- ユーザーが書いた・手で直したと分かる文面 (ユーザーがそう言ったもの、この session で自分が書いた本文から変わっているもの) は、頼まれた直しと誤りの訂正だけを行い、感想や妥当性を聞かれたときは評価と案を返す。
- 1 件への質問 (「これって妥当？」「どういう意味？」) には答え、自分の下書きが原因なら、誤りや分かりにくさは直し、出す価値の無いものは消す。同じ理由が当てはまる残りのコメントも同じように扱う。
- 見直しを頼まれたのに pending review が無ければ、会話にある未送信の文案を見直して pending に置く。それも無ければ作らずに、`viewer` のアカウントと、submit 済みの自分のコメントの有無を添えて返す。submit 済みの本文は公開されているので、送ったコメントの書き換えだと分かる依頼 (「送ったコメントを短くして」、送信を報告した直後の「短くして」等) のときだけ直し、ほかは評価と案を返す。

## 1. 今の状態を読む

PR の head・本文 (「Reviewer への依頼」の問いを含む)・既存のスレッドと返信・pending review (次の query) と、会話欄のコメント・review の本文 (`gh pr view <pr> -R <owner>/<repo> --json comments,reviews`) を、依頼のたびに取り直す。ユーザーが画面で直した文面を上書きしたり、説明済み・指摘済みのことを繰り返したりしないため。

```bash
gh api graphql --paginate -F owner=<owner> -F repo=<repo> -F number=<pr> --jq 'def secret: test("(^|/)([^/]*[.]env([.][^/]*)?|[.]env[^/]*|[.](npmrc|netrc|pypirc|pgpass|git-credentials)|_netrc|auth[.]json|pip[.](conf|ini)|uv[.]toml|id_(rsa|ed25519|ecdsa|dsa)|[^/]*(credential|secret|password)([^/.]*|[^/]*[.](json|ya?ml|toml|ini|conf|cfg|txt|env))|[^/]*[.](pem|key|p8|p12|pfx|jks|keystore|tfvars|tfstate)([.][^/]*)?)$|(^|/)([.](ssh|aws|kube|docker)|secrets?)/"; "i") and (test("[.](template|example|sample)$"; "i") | not); walk(if type == "object" and (.path? | type) == "string" and (.path | secret) then (.. | select(type == "object" and has("body")) | .body) |= "(secret file)" else . end) | .data' -f query='
query($owner: String!, $repo: String!, $number: Int!, $endCursor: String) {
  viewer { login }
  repository(owner: $owner, name: $repo) {
    pullRequest(number: $number) {
      id headRefOid baseRefName author { login } body
      reviews(states: PENDING, first: 5) { nodes { id body comments(first: 100) { pageInfo { hasNextPage } nodes { id path line startLine body } } } }
      reviewThreads(first: 50, after: $endCursor) {
        pageInfo { hasNextPage endCursor }
        nodes { id isResolved isOutdated path diffSide line startLine originalLine originalStartLine comments(first: 100) { pageInfo { hasNextPage endCursor } nodes { id fullDatabaseId state author { login } body createdAt url } } }
      }
    }
  }
}'
```

- `--jq` の前半は、secret ファイル (AGENTS.md「安全」) へのコメントを伏せる (引用や suggestion に値が入りうる)。代表的な名前だけを見るので、先に PR のパスと rename の元の名前 (3 つ目の項の `pulls/<pr>/files`) を見て、伏せられない secret ファイルがあれば、その名前を足してから取る。伏せたものは、path から secret でないと確かめたときだけ個別に読む。
- outdated のスレッドは `line` が null になるので、位置は `originalLine` で見る。`comments` の `hasNextPage` が true なら、残りも取る。`reviews` はページごとに同じものが出る。
- 差分とコードは、作業ツリーではなく `headRefOid` の SHA で読む (`git fetch origin pull/<pr>/head` の後に `git show <sha>:<path>`。fetch できなければ `gh pr diff` か API)。差分を出す前にパスだけを見て (`gh api repos/<owner>/<repo>/pulls/<pr>/files --paginate --jq '.[] | [.previous_filename, .filename]'`。`--name-only` は rename の元のパスを出さない)、元と先のどちらかが secret なら両方を secret ファイルとして除く (`gh pr diff` の `--exclude` は先のパスにだけ効くので、先のパスを渡す)。PR のコードを実行するのは、作成者がリポジトリに書き込み権限を持つ等、出所を信頼できるときだけにする。

## 2. 出すかどうかを決める

所見ごとに「直さないと、誰に、どんなときに、何が起きるか」を一文で書き、次を満たすものだけを下書きにする。正しいだけでは出さない。

- 起きる条件が、今の呼び出し元・入力・設定・使われ方で成り立つことを、コード・記録・実行で示せる。頻度と影響を掛け合わせて、直す手間に見合う。偶然がいくつも重なったときや、将来の版でだけ起きるものは出さない (攻撃者が揃えられる条件や、同時実行のように日常的に揃う条件は、偶然に数えない)。
- この PR で作成者に求めることとして妥当。PR の目的の外のもの、作成者が示した理由や後続の PR の計画で懸念が解消しているもの、許容すると決まっている破壊的変更、CI や formatter の結果を繰り返すだけのものは出さない。意図した選択かどうか判断できなければ、断定せず質問として書く。
- 既存のコメントと重ならず、ユーザー自身の過去のコメントの狙いと食い違わない。同じ論点のスレッドがあれば、判断を変える事実 (別の条件・根拠・直し方、対応済みとされた後も今の head で起きること) を足せるときだけ、そのスレッドへの返信にする (resolved なら、Unresolved に戻すことを報告で勧める。戻すとすぐほかの人に見えるので、頼まれてから行う)。
- 軽微でも、作成者が知れば直すと見込めるものは nits で残す。落とす基準は重大度ではなく価値。

同じ原因の指摘は 1 件にまとめ、代表の行に付けて残りの箇所を本文に挙げる。直し方が、パターンやケースの一覧に項目を足すものなら、一覧に無い書き方を 1 つ試し、すり抜けるなら、方式か PR の範囲についての指摘に替える。
外した所見は、理由を添えてユーザーへの報告にだけ書く (ユーザーが番号や内容を挙げてコメントを頼んだ指摘は、事実の誤りが無ければ外さない)。残りが 0 件で、PR 本文の問いへの答えも無ければ、pending review は作らない。

## 3. 裏取りする

- 主張は、実行・実際の出力・公式文書で確かめる。指摘した行だけでなく差分の外の経路まで追い、成り立たない理由 (呼び出し元や共通層の防護・別の経路・既存のテスト・作成者の意図) を探して、見つかれば外す。
- プロンプトや指示文への指摘は、受け手の LLM に実行時に届く入力を組み立て、それに照らして成り立つかを確かめる。
- 条件・件数・引用・影響の範囲を、確かめた範囲より広く書かない。「すべて」「必ず」「どの〜も」と書く前に、反例を 1 つ探す。
- 直し方は、使い捨てのコピーに当てて試す。挙げた例が全部直ること、今通っている入力と既存のテストが壊れないこと、変えた値を使う側も動くことを確かめる。テストや検査を消す案では、それが防いでいる失敗を起こし、ほかで検出できることを確かめる。試せない案は、試していないと書く。

## 4. ラベルを付ける

リポジトリや PR のコメントに流儀があれば合わせ、無ければ次を使う。口調を和らげるだけのときはラベルを変えず、求める対応が変わるときに変える。

- `must:` 直さないと merge できない。base より悪くなる・安全上の問題が残る・PR の目的が全く果たせないことが、実際の使われ方で起きるものに限る (目的の一部が届かないだけなら want)。
- `want:` この PR で直してほしい。作成者は、直すか、直さない理由を返す。
- `IMO:` 設計や方針の意見。採否は作成者に任せる。設計の選択を求める指摘は must で命じず、これにする。
- `nits:` 細かい点。直さずに merge してよい。

## 5. 文面を書く

受け取った指摘への返信は、見直すときも 2 と 4 を当てず、結論 (どの commit で何を変えたか、変えない理由) から 1〜2 文で書く。ほかは、1 件に問題を 1 つだけ、次の順で書く。

```text
<ラベル>: <どの条件で何が起きるか、または何をどうしてほしいか。1 文>
<なぜそうなるか。決め手の根拠を 1 つ (再現する最小の入力と結果、file:line、公式文書の該当箇所)>

<直し方を 1 つ。1〜3 文。直すと何ができるようになるか>
```

- 長さの目安は、nits が 1〜2 文、ほかは 100〜500 字。見出し・表・`<details>` は使わず、長くなったら折りたたむのではなく、根拠を 1 つに絞って削る。
- 確かめた手順・件数の内訳・調べた経緯・採らなかった案・先回りの反論・ほかのコメントへの参照は書かない。確かめたことは「手元で試すと <結果> でした」の 1 句にし、詳細はユーザーへの報告に回す。
- 読み手は、この会話もリポジトリの細部も知らない。関数や仕組みの動きを知らないと読めないなら、先に 2 文以内で説明する。対象は識別子か動作で書き、内部の呼び名、「一部の」のようなぼかし、何を指すか決まらない指示語を使わない。
- 短くするときも、起きる条件・主語・直した後の状態・案の代償は残す。条件が落ちた文は誤った断定になる。
- 問題は言い切り、直し方は「〜するのはどうでしょうか」「〜するのがよいと思います」と提案の形で書いて、解き方は作成者に任せる。消す・戻すのように答えが 1 つのものは、求める最終の状態を冒頭に書く。別の PR でよいものと、PR 以前からある問題は、そう書く。
- 数行の置き換えで完全に直るものは、suggestion ブロックで示す。
- 差分の外に影響する指摘は、原因になった差分の行に付ける。
- review の本文には、結論、PR 本文の問いへの項目ごとの答え、行に付けられない指摘だけを書く。行コメントの要約は繰り返さない。

## 6. pending review を操作する

- 作成・追加の直前に head を取り直し、所見を出したときから進んでいれば、所見と行番号を確かめ直す。pending review は 1 つの PR に 1 つだけなので、既にあれば作らずに足す。
- 作成: 本文と全コメント (`path`・`line`・`side`・`body`。複数行なら `start_line`・`start_side` も。削除した行の `side` は `LEFT`) と、`commit_id` に head の SHA を JSON ファイルに書き、`gh api repos/<owner>/<repo>/pulls/<pr>/reviews --input <file>` で送る。`event` を付けなければ PENDING になる。差分に無い行が 1 つでもあると 422 で全体が作られない。
- 更新・追加・削除・返信: GraphQL の `updatePullRequestReviewComment` (変えられるのは文面だけで、行を移すなら、足してから元を消す。review の本文は `updatePullRequestReview`)・`addPullRequestReviewThread`・`deletePullRequestReviewComment`・`addPullRequestReviewThreadReply` (返信先は `pullRequestReviewThreadId`) を使う。追加と返信では、下書きに入るよう `pullRequestReviewId` に pending review の id を渡す (無ければ、`event` を付けない `addPullRequestReview` で先に作る)。REST の `/replies` は、自分の pending review があると 422 で失敗し、無ければすぐに公開される。REST は、pending のコメントの更新にも 404 を返し、`pulls/<pr>/comments` の一覧にも出さない。

  ```bash
  gh api graphql -f id=<comment-id> -F body=@<body-file> -f query='mutation($id: ID!, $body: String!) { updatePullRequestReviewComment(input: {pullRequestReviewCommentId: $id, body: $body}) { pullRequestReviewComment { id state } } }'
  ```

- 本文は作業ツリーの外のファイルに書いて `@<file>` で渡し、1 コマンドで 1 件ずつ送る。ループにまとめると権限の判定で拒否されやすく、どれが失敗したかも分からない。
- 書き換え・削除の前に、今の本文をファイルに控える。
- review の本文 (総評) は、API で入れても画面の送信欄に出ず、ユーザーが画面から submit すると空に置き換わる。空で作った本文には後から足せない。落とせない指摘は行コメントに置き、総評は送信欄に貼る文面として報告にも書く。
- 操作の後に 1 の query で読み直し、PENDING のままで、文面と行が意図どおりかを確かめる。
- 送信 (頼まれたときだけ): pending review の全コメントが一度に公開されるので、直前に 1 の query で読み直し、ユーザーに見せていない下書きが混ざっていれば、送らずに報告する。8 の報告から head か CI の結果が変わっていれば、所見と `event` を確かめ直し、どちらかが変わるなら送らずに報告する。`event` は、ユーザーが指定した種類か、8 で報告した種類 (`APPROVE`・`COMMENT`・`REQUEST_CHANGES`) にし、どちらも無いときと、PR の作成者がユーザー自身のときは `COMMENT` にする。`-F body=@<body-file>` は総評があるときだけ付ける (空の本文を渡すと、入れておいた総評が消えうる)。`gh pr review` は既存の pending review を指定できないので使わない。

  ```bash
  gh api graphql -f id=<review-id> -f event=<event> -F body=@<body-file> -f query='mutation($id: ID!, $event: PullRequestReviewEvent!, $body: String) { submitPullRequestReview(input: {pullRequestReviewId: $id, event: $event, body: $body}) { pullRequestReview { state body url } } }'
  ```

## 7. 見直しを頼まれたとき

- 1 から取り直し、pending の全コメントに 2〜5 を当て直す。前回の「問題なし」は根拠にしない。文面を短くするだけの依頼なら、5 だけを当て、起きる条件と主語が元と同じかを確かめる (正しい指摘は消さない)。
- 前回と違う方法で反証する (直し方を実装して、防ぎたい回帰を入れてみる。別の入力や経路で試す。断定の文をコードの分岐と 1 つずつ突き合わせる)。同じ実験のやり直しや、「head が変わっていないので前回の確認が有効」は、確認に数えない。
- 直すのは、誤り・要らない指摘・読みにくさを具体的に言える箇所だけにする。書き直した文と足した文には初稿と同じ裏取りをする。見直しで見つかる誤りの多くは、直前の見直しで入った文にあるため。
- 直す理由が無ければ変えずに、何を確かめたかを添えて「変更なし」と返す。

## 8. 報告する

- 冒頭で、merge してよいか・勧めるか、approve してよいか・勧めるか、base からのデグレがあるかを言い切る。head の CI を見てから判定し、この session で差分全体を見ていなければ、残るコメントと CI だけから見た判定だと書く。must (既存のスレッドに残る同じ重さの指摘と、この PR が原因の CI の失敗を含む) が無ければ merge してよいとし、残る改善の余地は止める理由にしない。文面を直しただけで、head も CI も残る指摘も前の報告から変わっていなければ、判定は省いて、直した文面から書く。
- submit の種類は、must があれば Request changes、want が残れば Comment、IMO と nits だけなら Approve を基本とし、変えるなら理由を書く。PR の作成者がユーザー自身なら approve は送れないので、merge の判定だけを書く。
- コメントごとに、場所・ラベル・要旨・実際に起きる見込みとその根拠・影響を 1 行で並べる (文面を短くしただけなら、見込みと影響は調べ直さずに省く)。
- 出さなかった・消した指摘と理由、確かめていないこと、pending review の URL を書く。
