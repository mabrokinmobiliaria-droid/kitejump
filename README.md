# 🪁 KiteJump — saltos de kite y wing en tu Garmin Fénix 6 Pro

Open source (MIT) · registro 100 % offline · sin cuentas · sin redes sociales

| | |
|---|---|
| 🪁 / 🏄 | Elige **Kitesurf** o **Wingfoil** al empezar |
| 📈 | Cada salto: **altura**, **tiempo en el aire**, **distancia** y **velocidad de despegue** |
| 🏆 | **Récords** personales por deporte, con aviso "RECORD!" y vibración especial |
| ⚡ | **Velocidad** actual, máxima y media (nudos o km/h), distancia y pulso |
| 📺 | 4 pantallas en sesión (UP/DOWN): principal · últimos 5 saltos · datos · **mapa en directo** |
| 🗺️ | Al guardar: **mapa** (salida 🟢, llegada 🔴, saltos 🟡) + **estadísticas**: km, bordos, bordo más largo, distancia máx. a la salida, spot de salida → llegada |
| 📚 | **Historial** en el reloj (40 sesiones) con top 3 saltos |
| ⚙️ | **Ajustes**: altura mínima de aviso, vibración, unidades, calibración de altura |
| 💨 | **Viento** en 12 spots de Melilla, Málaga, Granada y Cádiz (Open-Meteo) |
| 🖥️ | **Simulador web** (`simulator/`) para probarla en el navegador |

## ❓ ¿Por qué Surfr y Hoolan no miden saltos en el Fénix 6 Pro?
| App | Fénix 6 Pro | Motivo |
|---|---|---|
| Hoolan | Solo GPS ("jumps pending") | Pide acelerómetro **y** giroscopio a ≥100 Hz |
| Surfr | Saltos solo tras sincronizar (Surfr.AI) | Los sensores van a ritmos algo distintos y el reloj no da marcas de tiempo para corregirlo |
| **KiteJump** | ✅ Saltos en directo | Acelerómetro a 25 Hz (tiempo en el aire) + **barómetro** (altura). No necesita giroscopio ni 100 Hz |

👉 Es una limitación de su método en este reloj, no algo que se desbloquee con una actualización.

## ⌚ Instalar (USB, 5 min)
1. 🔌 Conecta el Fénix 6 Pro al ordenador con su cable.
2. 📁 Ábrelo como unidad: **Windows** → aparece como `GARMIN`. **Mac** → instala [Android File Transfer](https://www.android.com/filetransfer/) u [OpenMTP](https://openmtp.ganeshrvel.com/) y ábrelo ahí.
3. ⬇️ Descarga [`KiteJump.prg`](KiteJump.prg) de este repositorio.
4. 📋 Cópialo en la carpeta `GARMIN/APPS/` del reloj.
5. ⏏️ Expulsa el reloj y desconéctalo. Espera unos segundos.
6. ▶️ En el reloj: **START → baja hasta KiteJump**. (Opcional: añádela a favoritos.)
7. 💨 Para el **viento**: móvil con la app **Garmin Connect** abierta y Bluetooth activo.

> Si no aparece: comprueba que el archivo esté en `GARMIN/APPS` (no en otra carpeta) y reinicia el reloj (mantén LIGHT 15 s).

## ▶️ Uso
| Botón | En sesión | En menús |
|---|---|---|
| START | Empezar / pausar → *Reanudar · Guardar · Descartar* | Elegir |
| UP / DOWN | Cambiar de pantalla | Moverse |
| BACK | Bloqueado mientras grabas | Volver |
| MENU (mantener UP) | — | Borrar sesión (en historial) |

En el historial y al guardar: **DOWN** = resumen → mapa → estadísticas.

## 🧠 Cómo mide el salto
```
agua (señal con ruido) ─► POP >1,6 g ─► vuelo (señal suave ≥0,3 s) ─► IMPACTO >2,2 g
                                  └── barómetro: pico − base = ALTURA ──┘
```
- Saltos ≥1,5 s → altura por **barómetro**. Más cortos → **g·t²/8** corregido (kite ×0,5 · wing ×0,8).
- No cuenta saltos de <1 s de aire ni si vas a <2 m/s (playa).
- 🎯 **Calibrar**: graba un salto en vídeo, compara y ajusta *Ajustes → Calibrar altura* (80-130 %).
- 🔧 Umbrales al principio de `source/JumpDetector.mc`. Test: `node simulator/test.js`.

## 🖥️ Simulador
Abre `simulator/index.html` (con un servidor local, p. ej. `python3 -m http.server` dentro de `simulator/`). Mismo algoritmo, mar y sensores simulados, tabla de salto real frente a medido.

## 🛠️ Compilar
Connect IQ SDK + clave de desarrollador:
```bash
monkeyc -d fenix6pro -f monkey.jungle -o bin/KiteJump.prg -y developer_key.der
```

## 📊 Archivo FIT
Cada salto es una **vuelta** (`jump_height`, `airtime`); la sesión trae `jumps`, `max_jump`, `max_airtime`. El FIT queda en `GARMIN/ACTIVITY` y se puede copiar por USB.
