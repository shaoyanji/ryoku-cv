# ryoku-cv

The CV page, on its own. A static copy of `/cv/ryoku/` from
[shaoyanji.is-a.dev](https://shaoyanji.is-a.dev), so the CV can change without
touching the blog.

Served at <https://shaoyanji.github.io/ryoku-cv/>.

## Layout

| Path | What it is |
| :--- | :--- |
| `index.html` | The page: the same markup as the site's `_tabs/cv-ryoku.html`, rendered once, no template engine |
| `assets/css/ryoku.css` | The Ryoku design system, periwinkle edition — tokens, type, hairlines, print rules |
| `assets/files/cv.pdf` · `cv-de.pdf` | The CV, English and German |
| `check-links.sh` | Gate: every published PDF is a `download` anchor that resolves, and no internal link is site-root |

No build step. Pages publishes the checkout, so what is committed is what is served.

## Why paths are relative

The page runs at `/<repo>/`, not at `/`. Anything starting `/assets/…` would
resolve against `shaoyanji.github.io` and 404, so links and the stylesheet are
relative and `check-links.sh` fails the build if a site-root path comes back.

## Edit

Change `index.html` for copy, `assets/css/ryoku.css` for design, replace the
PDFs for the documents. Then:

```sh
./check-links.sh .          # 0 = the page and both PDFs still line up
python3 -m http.server 8787 # preview at http://127.0.0.1:8787/
```

Push to `main`: the `Pages` workflow checks links, stages the tree and deploys.
