# Publicador automático de @weref_es (Instagram y X)

Cada 15 minutos GitHub ejecuta `publicar.ps1`, que publica lo que toque de `calendario.json`.

## Ahora: solo Instagram

X queda apagado (su acceso es de pago). Solo hace falta el secreto `IG_TOKEN`; los pasos 3 y los secretos de X y `GH_PAT` no son necesarios todavía. Para encenderlo: completar esos pasos, crear la variable `REDES` = `instagram,x` y preparar de nuevo las tandas con fechas futuras.

## Seguros

- Cada tanda lleva `aprobada`. Sin un «sí» a esa tanda con esas fechas, no sale.
- Interruptor general: variable de GitHub `ACTIVO` = `si`. Con cualquier otro valor solo ensaya.
- Nunca reintenta un envío dudoso. Si algo falla, la ejecución sale en rojo.
- Con más de 6 horas de retraso, no publica.

## Uso

Antes de preparar o subir una tanda, `git pull`: GitHub guarda aquí lo ya publicado (`estado.json`).

```powershell
powershell -ExecutionPolicy Bypass -File preparar.ps1 -Tanda presentacion -Desde 2026-12-16   # añadir -Aprobada tras el sí
powershell -ExecutionPolicy Bypass -File publicar.ps1                                          # ensayo, no publica
powershell -ExecutionPolicy Bypass -File pruebas.ps1                                           # pruebas sin internet
```

## Puesta en marcha (una vez, en este orden)

1. Instagram: pasar @weref_es a cuenta profesional de **empresa**.
2. Meta: crear un portfolio comercial y conectarlo a la app «WEREF Publicador». En «API setup with Unified login», crear la configuración (permisos `instagram_basic` e `instagram_content_publish`, con la duración más larga), añadir @weref_es como probador y generar el permiso (token). Se muestra una sola vez.
3. X (console.x.com): crear la app como **Web App** (con secreto), dirección de vuelta `http://127.0.0.1:8723/callback`, y cargar saldo.
4. GitHub: repositorio nuevo y **público** (Instagram tiene que poder descargar las imágenes). Subir solo las tandas aprobadas.
5. GitHub, secretos: `IG_TOKEN`, `X_CLIENT_ID`, `X_CLIENT_SECRET`, `X_REFRESH_TOKEN` (con `autorizar-x.ps1`) y `GH_PAT` (permiso solo de «Secrets» en ese repositorio, para guardar los permisos renovados).
6. Lanzar el flujo a mano en ensayo; después poner `ACTIVO` = `si`.

Las claves las escribe siempre el dueño. Nunca en el chat ni en un fichero.

## Sin probar contra los servicios reales

- Instagram: publicar, historias, descarga de imágenes desde GitHub, si exige la app en modo activo y cuánto dura el permiso (no se renueva solo; si caduca, la ejecución sale en rojo).
- X: autorización (vuelta a 127.0.0.1, permiso `media`), subida de imágenes y si caduca o cambia el permiso.
- GitHub: la ejecución programada (puede retrasarse unos minutos) y PowerShell 7.
- X no deja que un programa responda publicaciones si no le mencionan: la respuesta sale como publicación aparte.
