# Konvention: Aufrufer müssen genug Rechte gewähren

Gewährt ein Job mit `uses: ./.github/workflows/<atom>.yml` ein `permissions:`,
muss es mindestens das abdecken, was `<atom>.yml` auf Workflow-Ebene
deklariert (seit der Erweiterung unten: samt aller Jobblöcke, siehe R1).

Gate: [`tests/conventions/check-reusable-permissions.py`](../../tests/conventions/check-reusable-permissions.py)
· Tests: [`tests/shell/check-reusable-permissions.bats`](../../tests/shell/check-reusable-permissions.bats)

## Warum

Zu wenig zu gewähren lässt nicht den **Job** scheitern, sondern weist den
**gesamten Lauf** beim Start ab:

```
conclusion: startup_failure
```

Kein Job, kein Log, keine Annotation, nichts in der Actions-Oberfläche, das die
Ursache nennt. `actionlint` fängt es auch nicht — beide Dateien sind für sich
gültig, der Defekt steckt in ihrer **Beziehung**.

Gemessen an den Läufen `33074131069` und `33074876898`: die Nightly rief
`goreleaser.yml` mit

```yaml
permissions:
  contents: write
```

während `goreleaser.yml` `contents: write` **und** `packages: write`
deklariert. Alle 51 Jobs des Laufs hörten wegen einer fehlenden Zeile auf zu
existieren.

## Warum es so leicht zu übersehen ist

Weil es meistens gutgeht. `self-ci.yml` gewährt `version-badges.yml` genau
`contents: write` — und mehr deklariert das Atom nicht. Die beiden Mengen
stimmen durch die Beschaffenheit des Atoms überein, nicht durch eine Regel, an
die sich jemand halten musste.

## Was geprüft wird

Rangfolge `none` < `read` < `write`. Für jeden Job mit
`uses: ./.github/workflows/<x>.yml`, der **selbst** ein `permissions:`
deklariert, muss jeder von `<x>.yml` deklarierte Bereich mindestens so stark
gewährt sein.

Ein Job **ohne** `permissions:` wird bewusst nicht geprüft (Ausnahme: Aufrufe von `docker-build.yml`, siehe R2): er erbt die
Vorgaben des aufrufenden Workflows, und das ist eine andere, legitime Wahl.

## Erweiterung: Jobblöcke des Callee und `docker-build.yml`

**R1 – Bedarf des Callee.** Der Bedarf eines Callee ist die Vereinigung aus
seinem Workflow-Block und **allen** seinen Jobblöcken. GitHub prüft das
statisch: Ein Jobblock, den der Aufrufer nicht deckt, bricht den ganzen Lauf
mit `startup_failure` ab, auch wenn der Job per `if:` übersprungen würde. Ein
Callee ganz ohne Blöcke verlangt nichts.

**R2 – Eigener Block.** Ein Job mit `uses: …/docker-build.yml` (lokal oder
`owner/repo/.github/workflows/docker-build.yml@ref`) ohne `permissions:` ist ein
Fehler. Jeder Aufrufer nennt seine Rechte selbst: `contents: read`,
`packages: write`, `id-token: write`, `pull-requests: write`.

**R3 – `id-token`.** Ein solcher Job muss `id-token: write` enthalten, es sei
denn, er setzt `sign: false` **und** `attest: false` als Literale. Ein Ausdruck
(`${{ inputs.sign }}`) oder ein fehlender Input zählt als signierend. Seit
Stufe B trägt `docker-build.yml` keinen Workflow-Block mehr; die Jobs `sign` und
`id-token-check` erben die Rechte des Aufrufers. Die Vereinigung aus R1 enthält
damit kein `id-token`: Ein nicht signierender Aufruf ohne `id-token` besteht R1,
und R3 allein lässt einen signierenden ohne `id-token` durchfallen.

**R4 – Obergrenze.** Der Block eines `docker-build.yml`-Aufrufers darf nur
`contents: read`, `packages: write`, `id-token: write` und `pull-requests: write`
enthalten (oder eine schwächere Stufe davon), keinen weiteren Scope. Die Jobs
`sign` und `id-token-check` tragen keinen eigenen Block und erben ungekappt, was
der Aufrufer gewährt; früher kappte der Workflow-Block jeden Job auf diese vier.
R4 ist die einzige Kappung, die bleibt.

R2, R3 und R4 gelten für die Katalog-Workflows und für die gerenderten Goldens
(`tests/fixtures/onboard/*/expected/.github/workflows/*.yml`).

**Ausnahme (N4).** Die Kommentarzeile `# gate: expects-missing-id-token`
direkt über dem Job hebt R3 auf, nur in `.github/workflows/failure-paths-nightly.yml`
(ein Test, der beweist, dass der Aufruf ohne `id-token` scheitert). Anderswo ist
die Markierung selbst ein Fehler, und ebenso eine veraltete: Über einem Job, der
R3 gar nicht verletzt (mit `id-token: write`, mit `sign: false` und
`attest: false` als Literalen oder ohne Aufruf von `docker-build.yml`), meldet
das Gate „stale marker".
