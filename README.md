# 🪁 KiteJump — saltos de kite y wing en tu Garmin Fénix 6 Pro

Open source (MIT) · 100 % offline · sin cuentas · sin redes sociales

| | |
|---|---|
| 🪁 / 🏄 | Elige **Kitesurf** o **Wingfoil** al empezar |
| 📈 | Cada salto: **altura** (m) + **tiempo en el aire** (s), con vibración |
| ⚡ | **Velocidad** actual, máxima y media (nudos) + distancia |
| 🗺️ | Recorrido GPS en el archivo FIT de la actividad |
| 📚 | **Historial** en el reloj (últimas 40 sesiones) |
| 💨 | **Viento** en spots de Melilla, Málaga, Granada y Cádiz (Open-Meteo) |

## ⌚ Instalar (USB, 2 min)
1. Conecta el reloj al ordenador por USB.
2. Copia `KiteJump.prg` en la carpeta `GARMIN/APPS/`.
3. Desconecta → en el reloj: **START → Apps → KiteJump**.

## ▶️ Uso
| Botón | Acción |
|---|---|
| START | Empezar / pausar → menú *Reanudar · Guardar · Descartar* |
| BACK | Salir (bloqueado mientras grabas) |
| MENU (en historial) | Borrar sesión |
| START (en viento) | Actualizar |

## 🧠 Cómo mide el salto
```
agua (señal con ruido) ──► POP >1,6 g ──► vuelo (señal suave) ──► IMPACTO >2,2 g
                                   └── barómetro: pico − base = ALTURA ──┘
```
- Saltos ≥1,5 s → altura por **barómetro**.
- Saltos cortos → estimación **g·t²/8** corregida (kite ×0,5 · wing ×0,8).
- Ignora saltos si vas a < 2 m/s (evita falsos en la playa).

🔧 Umbrales en `source/JumpDetector.mc` (arriba del todo). Calíbralos con tus primeras sesiones.

## 💨 Viento
- Fuente: [Open-Meteo](https://open-meteo.com) (gratis, sin cuenta). Viento medio, racha, dirección y próximas 4 h.
- Es lo **único** que usa internet: lo saca del móvil por Bluetooth (app Garmin Connect abierta).
- 🎨 gris <12 kn · verde 12-25 · naranja 25-33 · rojo >33.
- Añadir spots: lista `SPOTS` en `source/Wind.mc`.

## 🛠️ Compilar
Connect IQ SDK + clave de desarrollador:
```bash
monkeyc -d fenix6pro -f monkey.jungle -o bin/KiteJump.prg -y developer_key.der
```

## 📊 Datos en Garmin Connect (opcional)
Si algún día sincronizas: cada salto aparece como una **vuelta** con `jump_height` y `airtime`, y la sesión trae `jumps`, `max_jump`, `max_airtime`.
