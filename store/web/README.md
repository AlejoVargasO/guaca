# Sitio web de Guaca (GitHub Pages)

Carpeta **autocontenida y publicable**: la landing (`index.html`), la política
de privacidad (`privacidad.html` — la copia CANÓNICA, referenciada por la ficha
de Play) y el ícono (`icon.png`).

## Publicarla (una vez, ~5 minutos)

1. Crea un repositorio **público** en GitHub llamado `guaca-web`
   (github.com → New repository → Public → sin README).
2. Desde esta carpeta (`store/web/`):
   ```bash
   git init
   git add .
   git commit -m "Sitio de Guaca: landing + política de privacidad"
   git branch -M main
   git remote add origin https://github.com/<TU-USUARIO>/guaca-web.git
   git push -u origin main
   ```
   (O con GitHub CLI: `gh repo create guaca-web --public --source . --push`.)
3. En el repo: **Settings → Pages → Build and deployment** →
   Source: *Deploy from a branch* → Branch: `main` / `/ (root)` → Save.
4. En 1–2 minutos el sitio queda en
   `https://<TU-USUARIO>.github.io/guaca-web/`.

## Las dos URLs que te piden

- **Play Console (perfil, "Sitio web")**:
  `https://<TU-USUARIO>.github.io/guaca-web/`
- **Ficha de Play (política de privacidad, OBLIGATORIA)**:
  `https://<TU-USUARIO>.github.io/guaca-web/privacidad.html`

## Mantenimiento

- Si cambias `privacidad.html`, actualiza la fecha de "Última actualización" y
  vuelve a hacer push al repo `guaca-web` (Pages se redepliega solo).
- Cuando la app esté publicada, en `index.html` hay un comentario con el botón
  real de Google Play para reemplazar el "Muy pronto".
