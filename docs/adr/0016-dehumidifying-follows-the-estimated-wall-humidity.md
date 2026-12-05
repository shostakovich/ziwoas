# The Entfeuchtung follows an estimated Wandfeuchte, not the room's humidity

The bedroom's dehumidifier hangs on a switchable Shelly plug and is run by ZiWoAS: its own
hygrometer stops the fan at its target and then no longer sees the room. What ZiWoAS switches
by is not the room's humidity but the humidity the room air has at the cold outer wall, the
**Wandfeuchte**, because the walls are poorly insulated and that is where mould grows.

The bedroom's history decided it. In November 2026 the room stood at 20.4 °C and 50 % on
average, never above 66 %: a threshold on the room's humidity would hardly ever have switched.
The same air at an outer wall estimated with a wall factor of 0.6 was at 80 % or more for 16 %
of the month, and up to 97 % in frost. In October, with 11.6 °C outside, it never was.

- **The wall is estimated, not measured.** Its inner surface lies between balcony and room
  temperature: `outdoor + wall factor × (room − outdoor)`. The Wandfeuchte is the room air's
  vapour pressure against saturation at that temperature. Room air comes from the **room
  reading** of the room the plug stands in, the outdoor temperature from the balcony sensor.
- **The wall factor is a setting** (0.3 to 0.9, 0.6 to start with), to be set from one infrared
  measurement of the coldest spot; the page shows the estimated wall temperature to compare.
  Between 0.5 and 0.7 lies the difference between running half of November and never.
- **Thresholds lean towards prevention**: on from 75 % Wandfeuchte, off at 70 %, and off below
  40 % room humidity whatever the wall says, and it starts only from two points above
  that. Mould needs about 80 % at the surface for long; the margin covers the estimate.
- **Without a fresh room or balcony value it is off**, never guessed.
- **A Ruhezeit is hard.** In it the Entfeuchtung never switches on and switches a running
  dehumidifier off. The history shows the peak in the evening and after getting up, not at
  night; a threshold of its own for the night was considered and left out.
- **A press holds for four hours**, also in a Ruhezeit, like a heater's (ADR-0013). A press is
  a manual command or a relay that changed after the last command, switched on the device;
  one from before the Entfeuchtung was switched on does not count.
  Unlike a lamp's plug (ADR-0010) this plug is switched off by ZiWoAS: that is the point of it.
- **One decision, once a minute.** `Ziwoas.Dehumidifying.Decision` folds press, Ruhezeit,
  climate and the plug's state into on or off; `Dehumidifying.TickJob` follows it with switch
  commands of the source `automation`. Settings and Ruhezeiten are rows per plug id, set on the
  plug's page (ADR-0004).

## Consequences

- SwitchBot sensors are polled every 15 minutes, so the Entfeuchtung reacts within that time.
  That also keeps the compressor from short cycles.
- The dehumidifier itself has to run whenever it has power: continuous mode or its lowest
  target. A full tank goes unnoticed, the plug stays on and draws nothing.
- The plug's own Schaltzeiten still switch it; the Entfeuchtung corrects that within a minute.
- The sensor measures the room's air, not the air behind a wardrobe at the wall. A wall factor
  set too high hides real risk; the infrared measurement is what makes the estimate hold.
