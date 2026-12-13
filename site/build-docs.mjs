// Renders the user guide, docs/guide/*.md, into public/docs/ as plain HTML pages, without a
// network or a dependency (Node 20+):
//
//   node site/build-docs.mjs
//
// public/docs/ is not committed: wrangler runs this before every deploy and preview
// (`build.command` in wrangler.jsonc), and the site workflow runs it before its checks. The order
// of the pages and their one-line summaries come from the Guide table of README.md, so a new page
// is listed there first. The pages share the header and footer of public/vs/codemagic/index.html.
//
// The Markdown is the subset the guide uses: ATX headings, paragraphs, fenced code (also inside
// list items), pipe tables, flat bulleted and numbered lists, and inline code, links, bold and
// italics. Heading ids follow GitHub's, so the guide's #fragment links keep working. A link to
// another guide page goes to its page here; any other repository path goes to GitHub.
import { readFileSync, writeFileSync, mkdirSync, rmSync, existsSync } from 'node:fs';
import { join, dirname, resolve, posix } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, '..');
const pub = join(here, 'public');
const out = join(pub, 'docs');
const origin = 'https://xpath.abdurahman.ly';
const repo = 'https://github.com/AbdurahmanAlmehdi/x-path';

// Sections of the guide the website leaves out, by page and heading. Linux iOS builds are
// experimental and not something the website offers (see the launch-readiness plan, H-05).
const skip = { runners: ['Linux iOS'] };

const fail = (message) => {
  console.error(`build-docs: ${message}`);
  process.exit(1);
};

const esc = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');

// GitHub's heading ids: lower case, punctuation dropped, each space a hyphen.
const slugOf = (text) => text.toLowerCase().replace(/[^\p{L}\p{N}\s_-]/gu, '').trim().replace(/\s/g, '-');
const plain = (text) => text.replace(/`/g, '').replace(/\*\*?/g, '').replace(/\[([^\]]*)\]\([^)]*\)/g, '$1');

// --- The pages, in the README's order -------------------------------------------------------

const readme = readFileSync(join(root, 'README.md'), 'utf8');
const guideTable = readme.split(/^## Guide$/m)[1]?.split(/^## /m)[0] ?? fail('README.md has no "## Guide" section');
const pages = [...guideTable.matchAll(/^\| \[([^\]]+)\]\(docs\/guide\/([\w-]+)\.md\) \| (.+) \|$/gm)].map((m) => ({
  name: m[1],
  slug: m[2],
  summary: m[3],
}));
if (!pages.length) fail('no pages in the Guide table of README.md');
for (const page of pages) {
  const file = join(root, 'docs/guide', `${page.slug}.md`);
  if (!existsSync(file)) fail(`README.md lists docs/guide/${page.slug}.md, which does not exist`);
  page.markdown = readFileSync(file, 'utf8');
}
const known = new Set(pages.map((p) => p.slug));

// --- Markdown --------------------------------------------------------------------------------

function href(url, page) {
  if (/^(https?:|mailto:)/.test(url) || url.startsWith('#')) return url;
  const [path, fragment] = url.split('#');
  const guide = path.match(/^([\w-]+)\.md$/);
  if (guide) {
    if (!known.has(guide[1])) fail(`${page.slug}.md links to ${url}, which is not in the Guide table`);
    const skipped = (skip[guide[1]] ?? []).map(slugOf);
    if (fragment && skipped.includes(fragment)) fail(`${page.slug}.md links to ${url}, a section the website leaves out`);
    return `/docs/${guide[1]}/${fragment ? `#${fragment}` : ''}`;
  }
  const target = posix.normalize(posix.join('docs/guide', path));
  if (target.startsWith('..')) fail(`${page.slug}.md links outside the repository: ${url}`);
  const kind = existsSync(join(root, target)) && !posix.extname(target) ? 'tree' : 'blob';
  return `${repo}/${kind}/main/${target}${fragment ? `#${fragment}` : ''}`;
}

function inline(text, page) {
  const codes = [];
  let s = text.replace(/(`+)([\s\S]*?[^`])\1(?!`)/g, (_, _ticks, code) => {
    codes.push(`<code>${esc(code.trim() || code)}</code>`);
    return `\u0000${codes.length - 1}\u0000`;
  });
  s = esc(s);
  s = s.replace(/&lt;(https?:\/\/[^\s&]+)&gt;/g, (_, url) => `<a href="${url}">${url}</a>`);
  s = s.replace(/\[([^\]]+)\]\(([^)\s]+)\)/g, (_, label, url) => `<a href="${esc(href(url.replace(/&amp;/g, '&'), page))}">${label}</a>`);
  s = s.replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>');
  s = s.replace(/(^|[^*\w])\*([^*\s][^*]*?)\*(?![*\w])/g, '$1<em>$2</em>');
  return s.replace(/\u0000(\d+)\u0000/g, (_, i) => codes[Number(i)]);
}

const indentOf = (line) => line.match(/^ */)[0].length;
const isFence = (line) => /^ *(```|~~~)/.test(line);
const isHeading = (line) => /^#{1,6} /.test(line);
const listMarker = (line) => line.match(/^( *)([-*]|\d+\.) +/);
const isTableAt = (lines, i) => /^\|.*\|\s*$/.test(lines[i]) && /^\|(\s*:?-+:?\s*\|)+\s*$/.test(lines[i + 1] ?? '');
const cells = (row) => row.trim().replace(/^\||\|$/g, '').split('|').map((c) => c.trim());

function blocks(lines, page, ids) {
  const html = [];
  let i = 0;
  while (i < lines.length) {
    const line = lines[i];
    if (!line.trim()) { i++; continue; }

    if (isFence(line)) {
      const indent = indentOf(line);
      const fence = line.trim().slice(0, 3);
      const body = [];
      for (i++; i < lines.length && !(lines[i].trim().startsWith(fence) && indentOf(lines[i]) <= indent); i++) {
        body.push(lines[i].slice(Math.min(indent, indentOf(lines[i]))));
      }
      i++;
      html.push(`<pre><code>${esc(body.join('\n'))}</code></pre>`);
      continue;
    }

    const heading = line.match(/^(#{1,6}) +(.*)$/);
    if (heading) {
      const level = heading[1].length;
      let id = slugOf(plain(heading[2]));
      for (let n = 1; ids.has(id); n++) id = `${slugOf(plain(heading[2]))}-${n}`;
      ids.add(id);
      html.push(`<h${level} id="${id}">${inline(heading[2], page)}</h${level}>`);
      i++;
      continue;
    }

    if (isTableAt(lines, i)) {
      const head = cells(lines[i]);
      const rows = [];
      for (i += 2; i < lines.length && /^\|/.test(lines[i]); i++) rows.push(cells(lines[i]));
      html.push(
        '<div class="table-scroll" tabindex="0"><table>',
        `<thead><tr>${head.map((c) => `<th scope="col">${inline(c, page)}</th>`).join('')}</tr></thead>`,
        `<tbody>${rows.map((r) => `<tr>${r.map((c) => `<td>${inline(c, page)}</td>`).join('')}</tr>`).join('\n')}</tbody>`,
        '</table></div>',
      );
      continue;
    }

    const marker = listMarker(line);
    if (marker) {
      const base = marker[1].length;
      const ordered = /\d/.test(marker[2]);
      const items = [];
      while (i < lines.length) {
        const m = listMarker(lines[i]);
        if (!m || m[1].length !== base || /\d/.test(m[2]) !== ordered) break;
        const content = m[0].length;
        const body = [lines[i].slice(content)];
        for (i++; i < lines.length; i++) {
          if (!lines[i].trim()) {
            const next = lines.slice(i).find((l) => l.trim());
            if (next === undefined || indentOf(next) < content) break;
            body.push('');
          } else if (indentOf(lines[i]) >= content) {
            body.push(lines[i].slice(content));
          } else if (!listMarker(lines[i]) && !isHeading(lines[i]) && !isFence(lines[i]) && body.at(-1) !== '') {
            body.push(lines[i].trim()); // a lazy continuation line
          } else break;
        }
        items.push(body);
      }
      const start = ordered && Number(marker[2]) !== 1 ? ` start="${Number(marker[2])}"` : '';
      const tag = ordered ? 'ol' : 'ul';
      html.push(`<${tag}${start}>`);
      for (const body of items) {
        const simple = !body.includes('') && !body.some(isFence) && !body.some((l) => listMarker(l));
        html.push(`<li>${simple ? inline(body.join('\n'), page) : blocks(body, page, ids)}</li>`);
      }
      html.push(`</${tag}>`);
      continue;
    }

    const para = [];
    while (i < lines.length && lines[i].trim() && !isFence(lines[i]) && !isHeading(lines[i]) && !listMarker(lines[i]) && !isTableAt(lines, i)) {
      para.push(lines[i].trim());
      i++;
    }
    html.push(`<p>${inline(para.join('\n'), page)}</p>`);
  }
  return html.join('\n');
}

// Drops the sections in `skip`: from the heading to the next heading of the same or a higher level.
function withoutSkipped(markdown, page) {
  const names = skip[page.slug] ?? [];
  const lines = markdown.split('\n');
  const kept = [];
  let dropping = 0;
  let inFence = false;
  for (const line of lines) {
    if (isFence(line)) inFence = !inFence;
    const heading = !inFence && line.match(/^(#{1,6}) +(.*)$/);
    if (heading && dropping && heading[1].length <= dropping) dropping = 0;
    if (heading && names.includes(heading[2].trim())) dropping = heading[1].length;
    if (!dropping) kept.push(line);
  }
  for (const name of names) {
    if (!lines.some((l) => l.replace(/^#+ +/, '') === name)) fail(`docs/guide/${page.slug}.md has no section "${name}" to leave out`);
  }
  return kept;
}

// --- Pages -----------------------------------------------------------------------------------

const shell = readFileSync(join(pub, 'vs/codemagic/index.html'), 'utf8');
const header = shell.match(/<header class="top">[\s\S]*?<\/header>/)?.[0] ?? fail('no header in vs/codemagic/index.html');
const footer = shell.match(/<footer class="foot">[\s\S]*?<\/footer>/)?.[0] ?? fail('no footer in vs/codemagic/index.html');
const nav = header.replace(' aria-current="page"', '').replace('<a href="/docs/">', '<a href="/docs/" aria-current="page">');
if (nav === header.replace(' aria-current="page"', '')) fail('the header of vs/codemagic/index.html has no /docs/ link');

const description = (text) => {
  const s = plain(text).replace(/\s+/g, ' ').trim();
  return s.length <= 160 ? s : `${s.slice(0, 157).replace(/\s+\S*$/, '')}…`;
};

const page = ({ path, title, summary, body }) => `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${esc(title)}</title>
<meta name="description" content="${esc(summary)}">
<link rel="canonical" href="${origin}${path}">
<meta name="color-scheme" content="light dark">
<meta name="theme-color" content="#F6F5F1" media="(prefers-color-scheme: light)">
<meta name="theme-color" content="#141412" media="(prefers-color-scheme: dark)">
<link rel="icon" href="/favicon.ico" sizes="any">
<link rel="icon" type="image/png" sizes="32x32" href="/favicon-32.png">
<link rel="icon" type="image/png" sizes="16x16" href="/favicon-16.png">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<meta property="og:type" content="article">
<meta property="og:site_name" content="XPath">
<meta property="og:title" content="${esc(title)}">
<meta property="og:description" content="${esc(summary)}">
<meta property="og:url" content="${origin}${path}">
<meta property="og:image" content="${origin}/assets/brand/social-card.png">
<meta property="og:image:width" content="1280">
<meta property="og:image:height" content="640">
<meta name="twitter:card" content="summary_large_image">
<link rel="preload" href="/assets/fonts/XPSans-Regular.woff" as="font" type="font/woff" crossorigin>
<link rel="stylesheet" href="/assets/xp-tokens.css">
<link rel="stylesheet" href="/assets/site.css">
</head>
<body>
<a class="skip" href="#main">Skip to content</a>
${nav}

<main id="main" class="docs">
<div class="wrap docs-layout">
<nav class="docs-nav" aria-label="Guide">
  <p class="label"><a href="/docs/">Guide</a></p>
  <ul>
${pages.map((p) => `    <li><a href="/docs/${p.slug}/"${path === `/docs/${p.slug}/` ? ' aria-current="page"' : ''}>${esc(p.name)}</a></li>`).join('\n')}
  </ul>
</nav>
<article class="doc">
${body}
</article>
</div>
</main>

${footer}
</body>
</html>
`;

rmSync(out, { recursive: true, force: true });
for (const p of pages) {
  const lines = withoutSkipped(p.markdown, p);
  const intro = p.markdown.split(/\n\s*\n/).find((b) => b.trim() && !b.startsWith('#')) ?? p.summary;
  const title = (lines.find((l) => /^# /.test(l)) ?? fail(`docs/guide/${p.slug}.md has no "# " title`)).slice(2);
  const body = `${blocks(lines, p, new Set())}
<p class="doc-source">This page is <a href="${repo}/blob/main/docs/guide/${p.slug}.md">docs/guide/${p.slug}.md</a> in the repository; changes to it go through a pull request there.</p>`;
  mkdirSync(join(out, p.slug), { recursive: true });
  writeFileSync(join(out, p.slug, 'index.html'), page({ path: `/docs/${p.slug}/`, title: `${plain(title)}: XPath docs`, summary: description(intro), body }));
}

writeFileSync(join(out, 'index.html'), page({
  path: '/docs/',
  title: 'XPath docs: the user guide',
  summary: 'The XPath user guide: install XPath, add a project, credentials, workflows, runners, the web dashboard, approvals, releases, agents through xp mcp, and troubleshooting.',
  body: `<p class="label">Docs</p>
<h1 id="title">The XPath guide</h1>
<p class="lede">How to install XPath, add your app, and release it to the stores from machines you own. New here? Start with the <a href="/docs/quickstart/">quickstart</a>.</p>
<ul class="rows docs-index">
${pages.map((p) => `  <li><h2><a href="/docs/${p.slug}/">${esc(p.name)}</a></h2><p>${inline(p.summary, p)}</p></li>`).join('\n')}
</ul>
<h2 id="reference">Reference</h2>
<p>How XPath works inside, for operators and contributors, is in <a href="${repo}/tree/main/docs/reference">docs/reference</a> on GitHub. The API is <a href="${repo}/blob/main/packages/xp_api/openapi.yaml">openapi.yaml</a>, the workflow format has a <a href="/schema/workflow-1.json">JSON Schema</a>, and the decisions behind the design are in <a href="${repo}/tree/main/docs/adr">docs/adr</a>.</p>`,
}));

console.log(`OK: ${pages.length + 1} docs pages in site/public/docs.`);
