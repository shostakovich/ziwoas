# ZiWoAS

Home automation for an apartment: power measurement and control (Solakon inverter,
Shelly plugs), lights, sensors, and weather — a single context.

## Language

### Switching

**Plug**:
A Shelly plug that switches and measures a consumer. It doesn't live in the database, but
as an entry in `config/ziwoas.yml`; DB rows reference it only via their string `id`.
_German UI_: Steckdose
_Avoid_: Plug (in German UI text), Device

**Switchable**:
Property of a plug that makes it visible to the schedule and the switch button in the
first place. Non-switchable plugs are only measured.
_German UI_: Schaltbar

**Switch time**:
A recurring rule for **one** plug: switch on or off at a time of day on a set of
weekdays. The smallest unit of the schedule.
_German UI_: Schaltzeit
_Avoid_: Schaltpunkt, Termin, Time window (that's the pair)

**Time window**:
A matched pair of an on and an off switch time ("on from 10:00 to 20:00"). A pure
presentation and interaction grouping — it doesn't exist for the edge calculation.
_German UI_: Zeitfenster
_Avoid_: Fenster, Intervall, Zeitraum

**Single switch**:
A switch time without a partner ("off daily at 22:00"). It switches and leaves the
opposite direction to the human.
_German UI_: Einzelschaltung

**Edge**:
The concrete point in time at which a switch time falls due — rule plus date. What the
scheduler actually works through.
_German UI_: Flanke
_Avoid_: Edge (in German UI text), Event, Trigger

**Grace**:
The deadline within which a missed edge is still made up. After that it lapses for good,
instead of switching late.
_German UI_: Karenz
_Avoid_: Grace Period (in German UI text; in code `Ziwoas.Switching.ScheduleTickJob.grace_s/0`),
Nachlauf, Toleranz

**Manual switch**:
A switch command that comes from the human — via the button in the app or on the device
itself. Counterpart to the switch coming from the schedule.
_German UI_: Manuelle Schaltung

**Press**:
The latest **manual switch** as an automation sees it: the manual command, or a relay that
changed after the last command because someone switched on the device itself. It holds for
four hours against the **dehumidifying**, as a heater's press holds against its windows.
`Ziwoas.Switching.Row.press/1`.
_German UI_: „Manuell geschaltet“
_Avoid_: Override, Übersteuerung

**Orphaned**:
State of a switch time whose plug is no longer switchable in `config/ziwoas.yml`, or is
missing entirely. It switches nothing but stays around and comes back to life as soon as
the plug returns.
_German UI_: Verwaist

**Unpowered**:
State of a lamp whose plug's relay is off: it cannot hear any command. Commanding it switches
the plug on and waits for the lamp to answer before the command goes out; the plug is never
switched off on the lamp's behalf (ADR-0010).
_German UI_: Stromlos
_Avoid_: Offline (that is a plug's state), Aus (the lamp may be set on), Unreachable

### Measuring

**Measurement**:
A single report from a plug: power in watts at a point in time. Shelly plugs report on
change, Fritz plugs are polled — so the intervals aren't even.
_German UI_: Messwert
_Avoid_: Sample (in German UI text), Messung

**Energy**:
An amount of energy as one value. Watt-hours are canonical — everything is summed,
subtracted and compared in Wh; kilowatt-hours are a display conversion, and rounding
happens only where a number is rendered. `Ziwoas.Energy`.
_German UI_: Energie
_Avoid_: kWh value, Wh float

**Offline**:
A plug from which no measurement has arrived for a while — unplugged, Wi-Fi gone, broker
dead. The deadline is fixed in `Ziwoas.Plugs.Measurement.offline_after_s/0` and applies equally
to all plugs: what's offline is neither shown nor counted. Zero watts isn't offline — a plug
with nothing running on it keeps on reporting.
_German UI_: Offline
_Avoid_: Stale (that's the inverter's deadline), Stumm, Abgezogen

**Stale**:
A reading from the inverter that's too old to describe its current state. Its own
deadline in `Ziwoas.Solakon.Reading.stale_after_s/0` — a plug and an inverter report at different
intervals for different reasons, which is why there are two deadlines and not one. If the
reading is stale, the inverter counts as offline and every value derived from it is
unknown, not zero.
_German UI_: Veraltet
_Avoid_: Offline (that's the state of a plug), Stale (in German UI text)

**Panel**:
One of the inverter's four PV inputs, each carrying a single module. All four are read and
stored on every reading — a panel without yield reports 0 W, it does not go absent. Total PV
power is their sum, never a figure stored in its own right. `Ziwoas.Solakon.Snapshot.panels/1`.
_German UI_: Panel
_Avoid_: String, Strang, MPPT-Eingang. `@pv_strings` in `Ziwoas.Solakon.Client` names the
Modbus layer, not the domain, and stays.

**Plug roster**:
The configured plugs together with their roles. The one place that knows who produces and
who consumes, and which sign a measurement carries — every reader asks the roster instead
of comparing roles itself. `Ziwoas.Plugs.Roster`, reachable as `Ziwoas.Config.plug_roster/1`.
_German UI_: Steckdosenverzeichnis
_Avoid_: Plug list, Registry, Verzeichnis (in German UI text)

**Submeter**:
A plug that hangs behind a consumer plug which already measures its power. It is measured and
can be switched, but enters no sum, chart or report and is no load for the **control** — its
energy counts once, under the plug in front of it. A role in `config/ziwoas.yml`, beside
producer and consumer.
_German UI_: Unterzähler
_Avoid_: Kind-Steckdose, Nested plug, Zwischenstecker

**Power series**:
The average power of a set of plugs over a run of equal time buckets. Producers report
feeding in as negative `apower_w`; the roster turns that into a positive production once, so
every reader downstream sees it so. A producer drawing power (the inverter charging from the
grid, or its standby) produces nothing, and its counter steps meanwhile count as no **energy**.
_German UI_: Messreihe
_Avoid_: Bucket list, Time series, Samples

**Live state**:
The household as it is right now, as one answer: every plug resolved against the **offline**
deadline, the inverter's newest reading against the **stale** deadline, and the energy flow that
follows from both. `Ziwoas.LiveState`, what the dashboard and the PV page show live. It owns
neither deadline — it is the one place they are applied together, which is why a plug the flow
dropped is offline in the same picture.
_German UI_: Live-Bild
_Avoid_: Live data, Snapshot, Live payload, Realtime state

### Room air

**Room reading**:
The value of one quantity — CO₂, particulate matter, VOC, NOx, temperature, humidity — for a
room at a point in time. It comes from the room's **lead sensor**, and from the **stand-in
sensor** for any quantity the lead sensor has no fresh value for. Sensors are recorded one by
one; the room reading is chosen when it is read, so a room never stores a value of its own.
_German UI_: Raumwert
_Avoid_: Sensorwert, Mittelwert (nothing is averaged across sensors)

**Lead sensor**:
The sensor a room's readings come from first, the one that measures the most quantities. It
counts for a quantity as long as its newest value for that quantity is fresh.
_German UI_: Leitsensor
_Avoid_: Hauptsensor, Primärsensor

**Stand-in sensor**:
A sensor in the same room that fills in what the lead sensor currently lacks. Its values are
shown as they are, not corrected towards the lead sensor, and always with their source.
_German UI_: Ersatzsensor
_Avoid_: Fallback, Backup-Sensor

**Air verdict**:
The worst level among a room's CO₂, PM2.5, PM10, VOC and NOx, read as advice on whether to air
the room. Temperature and humidity don't enter it.
_German UI_: Lüftungsempfehlung — „Luft gut“, „Bald lüften“, „Jetzt lüften“
_Avoid_: Luftqualitätsindex, AQI, Ampel (that is the CO₂ display alone)

**Ventilation hint**:
What airing the room would do right now, judged against the balcony: cool or warm it, when the
room is warm and outside is cooler or warmer; dry or humidify it, when the room's humidity is
off and the air outside holds less or more water. Says nothing when nothing is worth saying.
Separate from the **air verdict**, which says whether the air needs airing at all.
_German UI_: Lüftungshinweis — „Lüften kühlt“, „Lüften wärmt“, „Lüften trocknet“
_Avoid_: Lüftungsempfehlung (that is the air verdict), Feuchtehinweis

### Dehumidifying

**Dehumidifying**:
Running a dehumidifier on a switchable plug by the **wall humidity** of the room the plug
stands in, instead of by the device's own hygrometer (ADR-0016). Switched on per plug on its
page; `Ziwoas.Dehumidifying`.
_German UI_: Entfeuchtung
_Avoid_: Entfeuchter-Automatik, Trocknung, Hygrostat (that is the device's own)

**Wall humidity**:
The relative humidity the room's air has at the inner surface of the outer wall: the same
vapour at the wall's lower temperature. Estimated, never measured — the wall's temperature
lies between balcony and room by the **wall factor**. What mould risk is read from; the room's
own humidity can be comfortable while the wall is wet.
_German UI_: Wandfeuchte
_Avoid_: Schimmelrisiko, Taupunkt (a temperature, not a humidity), Oberflächenfeuchte

**Wall factor**:
How far the wall's inner surface follows the room: 0 is as cold as outside, 1 as warm as the
room. A property of the wall, set once from an infrared measurement of its coldest spot.
_German UI_: Wandfaktor
_Avoid_: Dämmwert, U-Wert, fRsi (in German UI text)

**Quiet time**:
A weekly window in which the **dehumidifying** never switches on and switches a running
dehumidifier off. Built like a **time window**, but it forbids instead of switching on; a
**manual switch** still holds through it.
_German UI_: Ruhezeit
_Avoid_: Nachtmodus, Sperrzeit, Zeitfenster (that switches a plug on)

### Control

**Control**:
Setting the inverter's output so it follows the household instead of a fixed schedule. It
works from what the plugs measure and from the battery's reaction — there is no
whole-house meter, so the grid flow itself is never seen. Control is therefore named after
what it follows, not after an export figure it cannot measure (ADR-0002).
_German UI_: Regelung, Auto-Regelung
_Avoid_: Nulleinspeisung, Zero export (both promise a measured quantity that does not
exist here), Steuerung (that is the one-way write, not the loop)

**Control tick**:
One pass of the loop: read the household, decide a target, write it to the inverter.
Everything the loop remembers between ticks is the target it actually wrote — an attempt
that never reached the inverter is not remembered. Each successful write also re-arms the
inverter's own remote-control watchdog, which is why a target is written every tick and
not only when it changes.
_German UI_: Regeltakt
_Avoid_: Zyklus, Durchlauf, Heartbeat

**Minimum charge**:
The state of charge the control will not discharge the battery below. Under it the loop gives
the house nothing, so all PV recharges the battery; five points under it the battery also
charges from the grid until it is back at the minimum; at it the loop passes on only what PV
brings in; one point above it, it follows the household again. Set on the PV page (10 to 90 %,
10 % by default), stored in the database, and written to the inverter's own minimum-SoC
register with the next **control tick**.
_German UI_: Mindestladung
_Avoid_: Mindestentladung, Entladetiefe (both name the discharge, not the level kept)

**Guaranteed floor**:
The lowest total consumption the measured consumers reached over the last 24 hours. Stands
in for the live sum whenever no fresh **measurement** is available: it is the amount that
can be covered without guessing.
_German UI_: Gesicherte Grundlast
_Avoid_: Grundlast alone (that is the general term), Baseline, Minimum

**Surplus control**:
The mode entered once the battery is full and still charging: the target no longer follows
consumption but the battery's reaction, rising while it charges and falling while it
discharges. The load-following target stays the lower bound, so measured consumption keeps
first claim. Power beyond that goes to unmeasured loads first and may leave the house.
_German UI_: Überschussregelung
_Avoid_: Einspeisung, Export mode, Overshoot

**Probe**:
A single small increase of the target, offered once when the battery is full and reported
PV has already been curtailed to near zero. If the battery keeps discharging, the probe is
rejected and not repeated until charging proves that surplus is back. The only way to ask
a question of a system that has stopped reporting the answer.
_German UI_: Tastversuch
_Avoid_: Test, Versuch alone, Ping

**Deadband**:
The band around zero within which the battery's measured power does not move the target.
Keeps noise from being read as a signal.
_German UI_: Totband
_Avoid_: Toleranz (that is the switching **grace**), Hysterese, Schwelle

### Sun

**Location**:
Where the house stands: its time zone and, once configured, its coordinates. The one thing the
sun, the weather station and every local clock hour are read against. A location without
coordinates is complete — the clock still runs — but then no **sun position** exists and no
weather is fetched; nothing else stands in for the missing coordinates.
_German UI_: Standort
_Avoid_: Ort, Position (that is the sun's), Koordinaten alone, Wetterstandort, Zeitzone alone
(that is one part of it)

**PV power**:
The DC power the inverter reads from its panels at a point in time: the sum of the four
**panels**, before battery and conversion. What the sun delivers to the array, not what the
house receives. Exists only since the inverter reports; the **energy** the producer plug
measures is a different quantity (AC, and since the battery also its discharge).

Before the inverter there is a **stand-in**: the producer plug's **energy** over one hour,
whose number in Wh is that hour's mean power in W. The sun calendar shows it in the same
strip and marks the day of the handover, because the shape of the year matters more there
than the difference between the two sides of the array. Nothing else substitutes the two —
the **yield ratio** and the panel comparison start at the inverter.
_German UI_: PV-Leistung
_Avoid_: Ertrag, Erzeugung (both are the plug's quantity), Production, Solar

**PV energy**:
**PV power** integrated over a period, in Wh — per hour or per day. The daily sum on the sun
calendar is this, not the plug's **energy**.
_German UI_: PV-Energie, "PV-Energie je Tag"
_Avoid_: Tagesertrag, Ertrag (the plug's energy), Yield

**Irradiance**:
Global radiation the weather station measured over an hour, per square metre. Comes from the
historic weather record, as average power (W/m²). The reference for what the sun offered,
independent of the array.
_German UI_: Einstrahlung
_Avoid_: Sonnenschein (that is minutes of sunshine), UV, Solar, Strahlung alone

**Clear sky**:
The radiation a cloudless sky would deliver at a **sun position**, computed from the sun's
height alone. Never measured, and no forecast — the upper edge the measured day is read
against, and the only line that exists for hours and months no station covered.
_German UI_: Wolkenloser Himmel
_Avoid_: Theorie alone, Ideal, Clear Sky (in German UI text), Einstrahlung (that is measured)

**Sun position**:
Where the sun stands for the configured location at a point in time: azimuth and elevation.
Computed, never measured.
_German UI_: Sonnenstand
_Avoid_: Sonnenbahn (that is the whole day's curve), Sonnenhöhe alone

**Sun path**:
The **sun positions** over one day at the **location**, each with its clock hour, from sunrise to
sunset. A property of the sun on that date, not of the chart that draws it: which days are worth
drawing and where the hours get marked is the chart's choice.
_German UI_: Sonnenbahn
_Avoid_: Tagbogen, Sonnenverlauf

**Yield ratio**:
**PV power** divided by **irradiance** for one hour, relative to the best hour ever observed.
Reads as "how much of what the sun offered arrived at the array". Below the best hour means
something stood in the way: **shading**, **curtailment**, or orientation.
_German UI_: Ausbeute
_Avoid_: Ertragsquote (Ertrag is the plug's quantity), Wirkungsgrad, Performance Ratio, Quote alone

**Shading**:
A **sun position** at which the **yield ratio** stays low again and again, because something
between sun and panel casts a shadow. A property of the garden, read off the map of sun
positions, never of a single hour.
_German UI_: Abschattung
_Avoid_: Schatten alone, Verschattung, Shadow

**Curtailment**:
The inverter holding **PV power** below what the sun offers because the battery is full and
nothing takes the surplus (ADR-0002). Looks like **shading** for an hour and is none. Counted
in the yield ratio on purpose: it is a state of the house, and one that is meant to disappear
once surplus is fed to the grid.
_German UI_: Drosselung
_Avoid_: Abregelung, Abschattung, Curtailment (in German UI text)

### Economics

**Self-consumption**:
The part of the producer plug's **energy** that the measured consumers took at the same moment:
per bucket the smaller of production and consumption, summed over the day. A lower bound — what
unmeasured loads take from the array is real but not provable, and does not count. Battery
discharge counts, because it leaves the inverter as AC just like PV does.
`Ziwoas.PowerSeries.self_consumed_wh/3`.
_German UI_: Eigenverbrauch
_Avoid_: Selbstverbrauch, Direktverbrauch, Gesicherter Eigenverbrauch (gesichert belongs to the
control's **guaranteed floor**), Eigenverbrauch for the quota (that is **Eigenverbrauchsquote**)

**Self-consumption quota**:
**Self-consumption** divided by the producer plug's **energy** over the same period. A ratio, never
an amount.
_German UI_: Eigenverbrauchsquote
_Avoid_: Eigenverbrauch alone, Self-use rate

**Electricity price**:
What one kilowatt-hour from the grid costs the household, from a date on: a price applies from its
date until the next one begins, and the first price also covers every earlier day. There is no
feed-in price — nothing is paid for exported energy.
_German UI_: Strompreis
_Avoid_: Tarif, Arbeitspreis, Einspeisevergütung

**Savings**:
**Self-consumption** priced at the **electricity price** valid on that day. Exported energy earns
nothing and cannot be measured here, so it is worth nothing (ADR-0003). Never derived from the
energy produced.
_German UI_: Ersparnis, "Gespart heute"
_Avoid_: Ertrag in €, Einnahmen, Vergütung, Gewinn, Rendite

**Cost item**:
One amount spent on the plant on one date: modules, inverter, battery, mounting, a repair, an
insurance year, a subsidy as a negative amount. Nothing repeats by itself — a recurring cost is
entered once per occurrence.
_German UI_: Kostenposten
_Avoid_: Investition, Anschaffung alone, Rechnung, Kosten (that is the sum)

**Acquisition cost**:
The sum of all **cost items**, whatever their date.
_German UI_: Anschaffungskosten
_Avoid_: Anlagenkosten, Gesamtkosten, Investitionssumme

**Data start**:
The first day for which a daily summary exists. **Savings** are summed from here, never
estimated for the time before — the plant may be older than its records.
_German UI_: Datenbeginn
_Avoid_: Inbetriebnahme, Installationsdatum, Start

**Payback**:
The day on which the **savings** since **data start** reach the **acquisition cost**. Until then
a projection: the remaining amount at the average daily savings of the last 365 days, or of all
days when there are fewer — and no date at all below 90 days of data.
_German UI_: Amortisation, "voraussichtliche Amortisation"
_Avoid_: ROI (in German UI text), Break-even, Rendite, Amortisationszeit (that is a duration, the
UI shows a date)
