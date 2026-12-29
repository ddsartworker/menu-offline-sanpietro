#!/usr/bin/env bash
# Pubblica lo snapshot sul branch `pages`. Se il menu e' identico cambia solo la
# data in version.json: il tablet confronta lo sha, quindi non riscarica niente,
# ma il pulsante in sala e la guardia sanno che il controllo c'e' stato. Il 29
# dicembre 2026 un menu giusto risultava "di 4 ore fa" ed e' sembrato fermo.
#
set -euo pipefail

DIST="${OUT_DIR:-dist}"
: "${GITHUB_REPOSITORY:?serve GITHUB_REPOSITORY}"
: "${GITHUB_TOKEN:?serve GITHUB_TOKEN}"

BOT_NAME="menu-bot"
BOT_MAIL="menu-bot@users.noreply.github.com"

# checkout e' shallow e non porta gli altri branch; al primo giro `pages` non
# esiste ancora, quindi l'errore va ignorato. Il `+` serve: con --depth=1 le
# storie non si toccano e git rifiuta l'aggiornamento come non-fast-forward, per
# cui il ciclo si confrontava per ore con la versione di quando era partito.
git fetch --depth=1 origin +pages:refs/remotes/origin/pages 2>/dev/null || true

new_sha=$(jq -r .sha256 "$DIST/version.json")
old_sha=$(git show refs/remotes/origin/pages:version.json 2>/dev/null | jq -r .sha256 || echo "")

if [ "$new_sha" = "$old_sha" ]; then
  echo "Menu invariato (${new_sha:0:12}...), si rinnova solo la data del controllo."
  messaggio="Menu controllato, invariato"
else
  echo "Menu cambiato: ${old_sha:0:12}${old_sha:+...} -> ${new_sha:0:12}..."
  messaggio="Menu aggiornato"
fi

cd "$DIST"
touch .nojekyll

# Si aggiunge un commit sopra la storia esistente invece di ricreare il branch e
# forzarlo: riscrivere la storia a ogni pubblicazione manda in errore la
# ricostruzione di GitHub Pages. Il repo non cresce comunque, perche' i font
# incorporati - 1,5 MB su 1,8 - sono identici a ogni giro e git li comprime via.
REMOTE="https://x-access-token:${GITHUB_TOKEN}@github.com/${GITHUB_REPOSITORY}.git"

rm -rf .git
git init -q -b pages
# Il repo appena creato non eredita l'identita' di quello esterno: va passata
# esplicitamente, altrimenti il commit fallisce con "empty ident name".
git config user.name "$BOT_NAME"
git config user.email "$BOT_MAIL"
git add -A

if git fetch -q --depth=1 "$REMOTE" pages 2>/dev/null; then
  # I file restano quelli nuovi, ma il commit si aggancia a quello pubblicato.
  git reset -q --soft FETCH_HEAD
  git add -A
fi

git commit -q -m "$messaggio $(date -u '+%F %H:%M') UTC"

# Due catture ravvicinate possono pubblicare quasi insieme e la seconda si
# vedrebbe respingere il push. Invece di perdere lo snapshot si ricalca il
# commit appena arrivato e si riprova una volta.
if ! git push -q "$REMOTE" pages 2>/dev/null; then
  echo "push respinto, mi riallineo e riprovo"
  git fetch -q --depth=1 "$REMOTE" pages
  git reset -q --soft FETCH_HEAD
  git add -A
  if git diff -q --cached --exit-code >/dev/null 2>&1; then
    echo "l'altra pubblicazione ha gia' portato lo stesso menu, niente da fare"
    exit 0
  fi
  git commit -q -m "$messaggio $(date -u '+%F %H:%M') UTC"
  git push -q "$REMOTE" pages
fi

echo "Pubblicato: $(( $(wc -c < menu.html) / 1024 )) KB"
