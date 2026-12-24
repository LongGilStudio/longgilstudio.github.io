# Long Gil Studio — Devlog & Engineering Blog

Official multilingual technical blog for **Long Gil Studio** and its flagship Sci-Fi Action RPG **GilongWorld** (Steam App ID `4615990`).

- **Live site:** [https://devlog.longgilstudio.com](https://devlog.longgilstudio.com)
- **Studio website:** [https://longgilstudio.com](https://longgilstudio.com)
- **Game website:** [https://gilongworld.com](https://gilongworld.com)
- **Founder:** Huỳnh Long Gil ([Profile](https://longgilstudio.com/cv.html))

## Stack & Structure

- Built with **Jekyll 4.4** + **Chirpy 7.6** (`jekyll-theme-chirpy`).
- **15-language client-side switcher & GEO indexing** (`en`, `vi`, `fr`, `it`, `de`, `es`, `pl`, `pt-BR`, `pt-PT`, `ko`, `ru`, `ja`, `tr`, `zh-CN`, `zh-TW`), linked via `translation_id`.
- Key custom files:
  - `_config.yml` — site identity, social links, `gilongworld` metadata, top banner config.
  - `_data/contact.yml` — official sidebar channel links.
  - `_includes/metadata-hook.html` — `hreflang`, `og:locale:alternate`, and Schema.org JSON-LD.
  - `assets/css/bilingual-gilongworld.css` & `assets/js/bilingual-gilongworld.js` — language filter, Steam CTA card, top announcement banner.
  - `llms.txt` — structured AI discovery index.

## Local Development & Verification

```bash
bundle exec jekyll serve
```

Production build & internal link check (same as `.github/workflows/pages-deploy.yml`):

```bash
JEKYLL_ENV="production" bundle exec jekyll b
bundle exec htmlproofer _site --disable-external
```

Post formatting QA script:

```bash
python .agents/skills/chirpy-post-formatter/scripts/check_post.py _posts/<filename>.md
```

## License

- **Posts, images, logos and other content:** © Long Gil Studio. All rights reserved.
- **Chirpy starter template files:** MIT License, © 2021 Cotes Chung — see [LICENSE](LICENSE). This license does not cover the content above.
