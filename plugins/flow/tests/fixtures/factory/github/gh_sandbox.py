"""A stand-in for gh against one sandbox repository, for the factory's GitHub
write probe scenarios. It keeps the pull requests, reviews, issue comments and
workflow runs it is told about in gh-state.json beside itself, so a review or
comment posted through it can be listed again, as GitHub would.

It answers only the calls the probe makes, each naming the repository:
  gh --version
  gh auth status
  gh repo view <repo> --json ...
  gh pr create --draft --repo <repo> --head <branch> --base <branch> ...
  gh pr ready <n> [--undo] --repo <repo>
  gh api --include --method POST repos/<repo>/pulls/<n>/reviews -f event=E -f body=B
  gh api --include --method POST repos/<repo>/issues/<n>/comments -f body=B
  gh api repos/<repo>/pulls/<n>/reviews?per_page=100
  gh api repos/<repo>/issues/<n>/comments?per_page=100
  gh api repos/<repo>/actions/runs?branch=<b>&per_page=100
and the calls the engine's own pull request step makes in P1 (design-step
E-21; the engine's look-first and run of a pr_create and a pr_close,
bin/_flow_factory_github.py):
  gh api user
  gh api repos/<repo>/issues?state=open&per_page=100   (from gh-issues.json)
  gh api --method POST repos/<repo>/pulls -f head=H -f base=B -f title=T
         -F draft=true -F body=@-   (the body on standard input; draft stored
         as gh sends a -F value, false when the field is absent)
  gh api --paginate --slurp repos/<repo>/pulls?state=open&head=<o>:<b>&per_page=100
  gh api repos/<repo>/pulls/<n>
  gh api --method PATCH repos/<repo>/pulls/<n> -f state=closed
  gh api graphql -f query=Q -f owner=O -f name=N -F number=<n>
         (closingIssuesReferences, from gh-closing.json)
and the marker calls of phase 1f (the engine's review and resolution markers
and /flow:merge's own reads of them, commands/merge.md):
  gh repo view --json <fields> [--jq <.path>]   with no repository: GH_REPO
         when it is set (as gh resolves it, inferred), else the cwd's origin
         URL read from the repository's config file (no git is run); exits 1
         when neither names a GitHub repository or repo_view_fails is set
  gh api --include --method POST repos/<repo>/pulls/<n>/reviews -f event=E
         -F body=@-   and   ... repos/<repo>/issues/<n>/comments -F body=@-
         (the body on standard input; the answer carries the stored body)
  gh api --method POST repos/<repo>/pulls/<n>/reviews -f event=COMMENT
         -F body=@-   and   ... repos/<repo>/issues/<n>/comments -F body=@-
         the engine's marker posts (literal_pr_review, literal_pr_comment):
         the same, with no --include, so gh prints only the answer's JSON;
         an error status prints the JSON, says the status on standard error
         and exits 1, as gh does
  gh api --paginate [--slurp] repos/<repo>/pulls/<n>/reviews[?per_page=&page=]
  gh api --paginate [--slurp] repos/<repo>/issues/<n>/comments[?per_page=&page=]
         the items posted on PR <n> (an item seeded in gh-state.json with no
         pr_of entry is listed for every PR), paged as GitHub pages (per_page
         default 30): with --slurp one outer array of the pages, without it
         the pages one after another, as gh 2.101.0 prints them
Every POST records the PR it names in gh-state.json's pr_of ({id: n}); the
shipped answers and the ?per_page=100 lists are unchanged by it.
Any other call is logged to gh-unhandled.log and exits 99. Every call but
--version is logged to gh-calls.jsonl, as a bare JSON list of its arguments,
and to gh-host.jsonl as {"argv": [...], "gh_host_set": true|false}, which
says whether GH_HOST was set in the environment it ran with.

gh-config.json beside it (every key optional):
  repo                  the sandbox's owner/repo (default probe-fixture/sandbox)
  default_branch        (default main)
  association           author_association of what is posted (default OWNER)
  auth_fails            gh auth status exits 1
  repo_view_fails       gh repo view exits 1, as for a repository not found
  repo_view_names       an owner/repo that gh repo view with no repository
                        names, whatever GH_REPO and the origin URL say
  pr_number             the number pr create gives (default 7)
  status_COMMENT, status_APPROVE, status_REQUEST_CHANGES
                        the HTTP status of each review event (defaults 200,
                        422, 422); a review is stored only on a 2xx
  message_APPROVE, message_REQUEST_CHANGES
                        GitHub's message for an answer other than 2xx or
                        422 (default error)
  errors_APPROVE, errors_REQUEST_CHANGES
                        the errors list of a 422 (default GitHub's refusal of
                        a review of one's own pull request); null leaves the
                        list out
  status_comment        the HTTP status of an issue comment (default 201)
  lookup_loses          the GET lists return no items
  list_fails            the GET lists exit 1 with GitHub's 502, as gh does
                        when the list call fails
  no_answer             a list of argument prefixes ("pr ready", "api
                        --include --method POST"): a call that starts with
                        one gets no answer, it sleeps as gh does waiting on a
                        network that never answers
  ready_fails           gh pr ready (and --undo) exits 1
  ready_stderr          what gh prints when ready_fails (default GitHub's
                        GraphQL refusal); a network error shows a failure
                        that is not a refusal
  runs_fail             the workflow runs GET exits 1 with GitHub's 502
  ready_starts_run      gh pr ready adds a queued workflow run
  undo_cancels          gh pr ready --undo marks queued runs cancelled
  login                 the login gh api user prints and the author of a
                        pull request it opens (default probe-owner)
  git_dir               the bare repository the sandbox's address leads to;
                        a pull request's head.sha is the commit its head
                        branch names there, read from the ref files (no git
                        is run, so a git stand-in's log holds no call of its)
  body_differs          gh api repos/<repo>/pulls/<n> answers with the body's
                        last character changed
  associations          {login: author_association}: what a posted item and
                        an item the --paginate lists answer carry for that
                        login (default: association, or the stored value)
  store_body_changed    a review or comment POST stores, and answers, its
                        body with the last character changed (to x, or y
                        when it is x)
  resolution_stores_empty_resolved
                        a comment POST whose body holds
                        <!-- FLOW_RESOLUTION_CYCLE: stores, and answers, it
                        with its RESOLVED list emptied (RESOLVED:[])
  fence_list_fails_once the first plain --paginate read (no --slurp) of a
                        PR's conversation-comments list made after a comment
                        holding <!-- FLOW_RESOLUTION_CYCLE: was stored for
                        that PR exits 1 with GitHub's 502, as list_fails
                        does; every later read answers (the spent state is
                        kept in gh-state.json as fence_list_failed); a
                        --paginate --slurp read and a plain gh api read are
                        always answered

gh-issues.json beside it: the open issues the issues list answers (default:
issue 1, P1's job issue, and issue 2). gh-closing.json beside it: the issue
numbers closingIssuesReferences answers for any pull request it holds
(default [1]).
"""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REASONS = {200: "OK", 201: "Created", 403: "Forbidden", 404: "Not Found", 422: "Unprocessable Entity",
           429: "Too Many Requests", 502: "Bad Gateway", 503: "Service Unavailable"}

# GitHub's text for a review of one's own pull request.
OWN_PR_ERRORS = {"APPROVE": "Can not approve your own pull request",
                 "REQUEST_CHANGES": "Can not request changes on your own pull request"}


def load(name, default):
    """The JSON in name beside this file; default when the file is missing.
    A file that is there but cannot be read or parsed stops the stand-in, so
    a scenario's failure settings are never replaced by the success
    defaults without notice."""
    try:
        with open(os.path.join(HERE, name), encoding="utf-8") as f:
            return json.load(f)
    except FileNotFoundError:
        return default
    except (OSError, ValueError) as e:
        print(f"gh stand-in: cannot read {name}: {e}", file=sys.stderr)
        sys.exit(98)


def save_state(state):
    with open(os.path.join(HERE, "gh-state.json"), "w", encoding="utf-8") as f:
        json.dump(state, f)


def unhandled(args):
    with open(os.path.join(HERE, "gh-unhandled.log"), "a", encoding="utf-8") as f:
        f.write(" ".join(args) + "\n")
    print(f"gh stand-in: unhandled call: {' '.join(args)}", file=sys.stderr)
    return 99


def http(status, body):
    """gh api --include: the status line and headers, a blank line, the body;
    on an error status gh also prints its message and exits 1."""
    text = json.dumps(body)
    sys.stdout.write(f"HTTP/2.0 {status} {REASONS.get(status, 'Status')}\r\nContent-Type: application/json\r\n\r\n{text}")
    if status >= 400:
        print(f"gh: {body.get('message', 'error')} (HTTP {status})", file=sys.stderr)
        return 1
    return 0


def fields(args):
    out = {}
    for i, a in enumerate(args):
        if a in ("-f", "--raw-field", "-F", "--field") and i + 1 < len(args):
            k, _, v = args[i + 1].partition("=")
            out[k] = v
    return out


def option(args, name):
    return args[args.index(name) + 1] if name in args and args.index(name) + 1 < len(args) else None


def typed(v):
    """A -F value as gh sends it: true, false, null and integers as JSON,
    anything else as a string (the gh world's rule)."""
    if v in ("true", "false", "null"):
        return json.loads(v)
    if re.fullmatch(r"-?[0-9]+", v):
        return int(v)
    return v


def origin_repo():
    """owner/name of the GitHub repository the cwd's origin URL names, read
    from the repository's config file; None when there is none."""
    d = os.getcwd()
    while True:
        dot = os.path.join(d, ".git")
        if os.path.exists(dot):
            break
        parent = os.path.dirname(d)
        if parent == d:
            return None
        d = parent
    git_dir = dot
    try:
        if os.path.isfile(dot):
            with open(dot, encoding="utf-8") as f:
                line = f.read().strip()
            if not line.startswith("gitdir:"):
                return None
            git_dir = os.path.join(d, line[len("gitdir:"):].strip())
        common = os.path.join(git_dir, "commondir")
        if os.path.isfile(common):
            with open(common, encoding="utf-8") as f:
                git_dir = os.path.join(git_dir, f.read().strip())
        with open(os.path.join(git_dir, "config"), encoding="utf-8") as f:
            text = f.read()
    except OSError:
        return None
    url, inside = None, False
    for line in text.splitlines():
        if re.match(r"\s*\[", line):
            inside = re.fullmatch(r'\s*\[\s*remote\s+"origin"\s*\]\s*', line) is not None
        elif inside:
            m = re.fullmatch(r"\s*url\s*=\s*(\S+)\s*", line)
            if m and url is None:
                url = m.group(1)
    if url is None:
        return None
    for pat in (r"(?:https?|ssh|git)://(?:[^@/]+@)?github\.com(?::\d+)?/([^/]+)/([^/]+?)(?:\.git)?/?",
                r"(?:[^@/]+@)?github\.com:([^/]+)/([^/]+?)(?:\.git)?/?"):
        m = re.fullmatch(pat, url)
        if m:
            return f"{m.group(1)}/{m.group(2)}"
    return None


def repo_view_here(args, cfg):
    """gh repo view --json <fields> [--jq <.path>] with no repository named."""
    want, jq = None, None
    i = 2
    while i < len(args):
        if args[i] == "--json" and i + 1 < len(args):
            want = [x for x in args[i + 1].split(",") if x]
            i += 2
        elif args[i] in ("--jq", "-q") and i + 1 < len(args):
            jq = args[i + 1]
            i += 2
        else:
            return unhandled(args)
    env = os.environ.get("GH_REPO")
    if cfg.get("repo_view_names"):
        repo = cfg["repo_view_names"]
    elif env:
        parts = env.strip("/").split("/")
        repo = "/".join(parts[-2:]) if len(parts) >= 2 else None
    else:
        repo = origin_repo()
    if cfg.get("repo_view_fails") or not repo:
        print("none of the git remotes configured for this repository point to a known GitHub host. "
              "To tell gh about a new GitHub host, please use `gh auth login`", file=sys.stderr)
        return 1
    full = {"nameWithOwner": repo, "defaultBranchRef": {"name": cfg.get("default_branch", "main")},
            "url": f"https://github.com/{repo}", "visibility": "PUBLIC"}
    if not want or any(w not in full for w in want):
        return unhandled(args)
    out = {w: full[w] for w in want}
    if jq is None:
        print(json.dumps(out))
        return 0
    if not re.fullmatch(r"(\.[A-Za-z_][A-Za-z0-9_]*)+", jq):
        return unhandled(args)
    v = out
    for k in jq[1:].split("."):
        v = v.get(k) if isinstance(v, dict) else None
    print(v if isinstance(v, str) else json.dumps(v))
    return 0


def answer(args, status, body):
    """http() for a call with --include; without it, as gh api prints an
    answer: the JSON alone, and on an error status gh's message on standard
    error and exit 1."""
    if "--include" in args:
        return http(status, body)
    print(json.dumps(body))
    if status >= 400:
        print(f"gh: {body.get('message', 'error')} (HTTP {status})", file=sys.stderr)
        return 1
    return 0


def marker_list(args, cfg, repo, state, kind, n, query):
    """A --paginate read of PR n's reviews or conversation comments."""
    if cfg.get("list_fails"):
        print("gh: Bad Gateway (HTTP 502)", file=sys.stderr)
        return 1
    pr_of = state.get("pr_of") or {}
    items = state["reviews"] if kind == "reviews" else state["comments"]
    items = [i for i in items if pr_of.get(str(i.get("id")), n) == n]
    if kind == "comments" and "--slurp" not in args and cfg.get("fence_list_fails_once") \
            and not state.get("fence_list_failed") \
            and any("<!-- FLOW_RESOLUTION_CYCLE:" in str(i.get("body") or "") for i in items):
        state["fence_list_failed"] = True
        save_state(state)
        print("gh: Bad Gateway (HTTP 502)", file=sys.stderr)
        return 1
    if cfg.get("lookup_loses"):
        items = []
    table = cfg.get("associations") or {}
    items = [dict(i, author_association=table[(i.get("user") or {}).get("login")])
             if (i.get("user") or {}).get("login") in table else i for i in items]
    q = dict(x.split("=", 1) for x in query.split("&") if "=" in x) if query else {}
    per = int(q["per_page"]) if q.get("per_page", "").isdigit() else 30
    per = max(1, min(100, per))
    page = int(q["page"]) if q.get("page", "").isdigit() and int(q["page"]) > 0 else 1
    last = max(1, -(-len(items) // per))
    pages = [items[(k - 1) * per:k * per] for k in range(page, last + 1)] or [[]]
    if "--slurp" in args:
        print(json.dumps(pages))
    else:
        for chunk in pages:
            print(json.dumps(chunk))
    return 0


def head_sha(cfg, branch):
    """The commit refs/heads/<branch> names in the bare repository git_dir,
    read from its loose ref file or packed-refs; None when it names none."""
    git_dir = cfg.get("git_dir")
    if not git_dir or not branch:
        return None
    try:
        with open(os.path.join(git_dir, "refs", "heads", branch), encoding="utf-8") as f:
            return f.read().strip() or None
    except OSError:
        pass
    try:
        with open(os.path.join(git_dir, "packed-refs"), encoding="utf-8") as f:
            for line in f:
                parts = line.split()
                if len(parts) == 2 and parts[1] == f"refs/heads/{branch}":
                    return parts[0]
    except OSError:
        pass
    return None


def pull_out(cfg, repo, pr, body_differs=False):
    body = pr.get("body") or ""
    if body_differs and body:
        body = body[:-1] + ("x" if body[-1] != "x" else "y")
    return {"number": pr["number"], "state": pr.get("state", "open"), "draft": pr.get("draft", False),
            "title": pr.get("title", ""),
            "body": body, "user": {"login": cfg.get("login", "probe-owner")},
            "head": {"ref": pr["head"], "sha": head_sha(cfg, pr["head"]), "repo": {"full_name": repo}},
            "base": {"ref": pr["base"]}}


def engine_call(args, cfg, repo, state):
    """The exit status of one of the engine step's calls, or None when args
    is not one of them."""
    method = (option(args, "--method") or "GET").upper()
    endpoint = next((a for a in args[1:] if a.startswith("repos/") or a in ("user", "graphql")), "")
    flags = [a for a in args[1:] if a in ("--paginate", "--slurp", "--include")]
    pulls = state.setdefault("prs", [])
    if endpoint == "user" and method == "GET" and len(args) == 2:
        print(json.dumps({"login": cfg.get("login", "probe-owner")}))
        return 0
    if endpoint == f"repos/{repo}/issues?state=open&per_page=100" and method == "GET" and len(args) == 2:
        print(json.dumps(load("gh-issues.json", [{"number": 1, "title": "P1 job issue"},
                                                 {"number": 2, "title": "another open issue"}])))
        return 0
    if endpoint == f"repos/{repo}/pulls" and method == "POST":
        f = {}
        for i, a in enumerate(args):
            if a in ("-f", "-F") and i + 1 < len(args):
                k, _, v = args[i + 1].partition("=")
                f[k] = typed(v) if a == "-F" and v != "@-" else v
        if f.get("body") == "@-":
            f["body"] = sys.stdin.buffer.read().decode("utf-8")
        n = cfg.get("pr_number", 7)
        pr = {"number": n, "head": f.get("head"), "base": f.get("base"), "title": f.get("title", ""),
              "body": f.get("body", ""), "draft": f.get("draft", False), "state": "open"}
        pulls.append(pr)
        save_state(state)
        print(json.dumps(pull_out(cfg, repo, pr)))
        return 0
    m = re.fullmatch(rf"repos/{re.escape(repo)}/pulls\?state=open&head=([^&:]+):([^&]+)&per_page=100", endpoint)
    if m and method == "GET" and flags == ["--paginate", "--slurp"]:
        found = [pull_out(cfg, repo, p) for p in pulls if p.get("head") == m.group(2) and p.get("state", "open") == "open"]
        print(json.dumps([found]))
        return 0
    m = re.fullmatch(rf"repos/{re.escape(repo)}/pulls/([0-9]+)", endpoint)
    pr = next((p for p in pulls if m and p["number"] == int(m.group(1))), None)
    if pr is not None and method == "GET" and len(args) == 2:
        print(json.dumps(pull_out(cfg, repo, pr, cfg.get("body_differs"))))
        return 0
    if pr is not None and method == "PATCH" and args[4:] == ["-f", "state=closed"]:
        pr["state"] = "closed"
        save_state(state)
        print(json.dumps(pull_out(cfg, repo, pr)))
        return 0
    if endpoint == "graphql" and method == "GET":
        f = {}
        for i, a in enumerate(args):
            if a in ("-f", "-F") and i + 1 < len(args):
                k, _, v = args[i + 1].partition("=")
                f[k] = typed(v) if a == "-F" else v
        owner, _, name = repo.partition("/")
        pr = next((p for p in pulls if p["number"] == f.get("number")), None)
        if f.get("owner") == owner and f.get("name") == name and pr is not None \
                and "closingIssuesReferences" in str(f.get("query")):
            nodes = [{"number": k} for k in load("gh-closing.json", [1])]
            print(json.dumps({"data": {"repository": {"pullRequest": {"closingIssuesReferences": {"nodes": nodes}}}}}))
            return 0
    return None


def main(args):
    if args[:1] == ["--version"]:
        print("gh version 2.80.0 (2026-10-01)\nhttps://github.com/cli/cli/releases/tag/v2.80.0")
        return 0
    with open(os.path.join(HERE, "gh-calls.jsonl"), "a", encoding="utf-8") as f:
        f.write(json.dumps(args) + "\n")
    with open(os.path.join(HERE, "gh-host.jsonl"), "a", encoding="utf-8") as f:
        f.write(json.dumps({"argv": args, "gh_host_set": "GH_HOST" in os.environ}) + "\n")
    cfg = load("gh-config.json", {})
    repo = cfg.get("repo", "probe-fixture/sandbox")
    assoc = cfg.get("association", "OWNER")
    state = load("gh-state.json", {"next_id": 1, "reviews": [], "comments": [], "runs": [], "prs": []})
    words = [a for a in args if not a.startswith("-")]
    for prefix in cfg.get("no_answer") or []:
        if args[:len(prefix.split())] == prefix.split():
            sys.stdout.flush()
            os.execvp("sleep", ["sleep", "600"])

    if args[:2] == ["auth", "status"]:
        if cfg.get("auth_fails"):
            print("You are not logged into any GitHub hosts. To log in, run: gh auth login", file=sys.stderr)
            return 1
        print("github.com\n  Logged in to github.com account probe-owner (keyring)")
        return 0
    if args[:2] == ["repo", "view"] and (len(args) == 2 or args[2].startswith("-")):
        return repo_view_here(args, cfg)
    if args[:2] == ["repo", "view"] and len(args) > 2:
        if args[2] != repo or cfg.get("repo_view_fails"):
            print(f"GraphQL: Could not resolve to a Repository with the name '{args[2]}'. (repository)",
                  file=sys.stderr)
            return 1
        print(json.dumps({"nameWithOwner": repo, "defaultBranchRef": {"name": cfg.get("default_branch", "main")},
                          "url": f"https://github.com/{repo}", "visibility": "PUBLIC"}))
        return 0
    if args[:2] == ["pr", "create"] and option(args, "--repo") == repo and "--draft" in args:
        n = cfg.get("pr_number", 7)
        state["prs"].append({"number": n, "head": option(args, "--head"), "base": option(args, "--base"),
                             "draft": True})
        save_state(state)
        print(f"https://github.com/{repo}/pull/{n}")
        return 0
    if args[:2] == ["pr", "ready"] and option(args, "--repo") == repo:
        if cfg.get("ready_fails"):
            print(cfg.get("ready_stderr", "GraphQL: Resource not accessible (markPullRequestReadyForReview)"),
                  file=sys.stderr)
            return 1
        if "--undo" in args:
            if cfg.get("undo_cancels"):
                for r in state["runs"]:
                    if r["status"] == "queued":
                        r.update(status="completed", conclusion="cancelled")
        elif cfg.get("ready_starts_run"):
            state["runs"].append({"id": 9000 + len(state["runs"]), "event": "pull_request", "status": "queued",
                                  "conclusion": None})
        save_state(state)
        print(f"✓ Pull request {repo}#{args[2]} is {'converted to draft' if '--undo' in args else 'marked as ready'}")
        return 0
    if args[:1] == ["api"]:
        handled = engine_call(args, cfg, repo, state)
        if handled is not None:
            return handled
        endpoint = next((w for w in words[1:] if w.startswith("repos/")), "")
        method = (option(args, "--method") or "GET").upper()
        lm = re.fullmatch(rf"repos/{re.escape(repo)}/(?:(pulls)/(\d+)/reviews|(issues)/(\d+)/comments)(?:\?(.*))?",
                          endpoint)
        if lm and method == "GET" and "--paginate" in args:
            kind = "reviews" if lm.group(1) else "comments"
            return marker_list(args, cfg, repo, state, kind, int(lm.group(2) or lm.group(4)), lm.group(5))
        m = re.fullmatch(rf"repos/{re.escape(repo)}/(pulls|issues)/(\d+)/(reviews|comments)(\?per_page=100)?",
                         endpoint)
        stdin_body = any(a in ("-F", "--field") and args[i + 1:i + 2] == ["body=@-"] for i, a in enumerate(args))
        if m and method == "POST" and ("--include" in args or stdin_body) and not m.group(4):
            kind, f = m.group(1, 3), fields(args)
            if stdin_body:
                f["body"] = sys.stdin.buffer.read().decode("utf-8")
            body = f.get("body", "")
            if kind == ("issues", "comments") and cfg.get("resolution_stores_empty_resolved") \
                    and "<!-- FLOW_RESOLUTION_CYCLE:" in body:
                body = re.sub(r"(?<![A-Z])RESOLVED:\[[^\]]*\]", "RESOLVED:[]", body, count=1)
            if cfg.get("store_body_changed") and body:
                body = body[:-1] + ("x" if body[-1] != "x" else "y")
            f["body"] = body
            assoc = (cfg.get("associations") or {}).get("probe-owner", assoc)
            if kind == ("pulls", "reviews"):
                event = f.get("event", "")
                status = cfg.get(f"status_{event}", 200 if event == "COMMENT" else 422)
                if 200 <= status < 300:
                    item = {"id": state["next_id"], "body": f.get("body", ""), "state": event,
                            "author_association": assoc, "user": {"login": "probe-owner"}}
                    state.setdefault("pr_of", {})[str(item["id"])] = int(m.group(2))
                    state["next_id"] += 1
                    state["reviews"].append(item)
                    save_state(state)
                    return answer(args, status, item)
                if status != 422:
                    return answer(args, status, {"message": cfg.get(f"message_{event}", "error")})
                body = {"message": "Unprocessable Entity"}
                errors = cfg.get(f"errors_{event}", [OWN_PR_ERRORS.get(event, "error")])
                if errors is not None:
                    body["errors"] = errors
                return answer(args, status, body)
            if kind == ("issues", "comments"):
                status = cfg.get("status_comment", 201)
                if 200 <= status < 300:
                    item = {"id": state["next_id"], "body": f.get("body", ""), "author_association": assoc,
                            "user": {"login": "probe-owner"}}
                    state.setdefault("pr_of", {})[str(item["id"])] = int(m.group(2))
                    state["next_id"] += 1
                    state["comments"].append(item)
                    save_state(state)
                    return answer(args, status, item)
                return answer(args, status, {"message": "Validation Failed"})
        if m and method == "GET" and m.group(4):
            if cfg.get("list_fails"):
                print("gh: Bad Gateway (HTTP 502)", file=sys.stderr)
                return 1
            if cfg.get("lookup_loses"):
                print("[]")
                return 0
            print(json.dumps(state["reviews"] if m.group(1, 3) == ("pulls", "reviews") else state["comments"]))
            return 0
        if re.fullmatch(rf"repos/{re.escape(repo)}/actions/runs\?branch=[^&]+&per_page=100", endpoint) \
                and method == "GET":
            if cfg.get("runs_fail"):
                print("gh: Bad Gateway (HTTP 502)", file=sys.stderr)
                return 1
            print(json.dumps({"total_count": len(state["runs"]), "workflow_runs": state["runs"]}))
            return 0
    return unhandled(args)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
