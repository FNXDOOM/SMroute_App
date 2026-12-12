# Maps

The Driver Console and Carpool Run load [OpenStreetMap Standard](https://www.openstreetmap.org/copyright)
directly. The preview keeps the console scrollable; **Explore map** enables
panning and zooming, and the crosshair fits the trip and the reported vehicle
position. If street tiles fail, drivers can retry without losing trip markers.

Passenger maps prefer Stadia `alidade_smooth_dark` through the authenticated
backend proxy (`GET /maps/stadia/resource/tiles/alidade_smooth_dark/{z}/{x}/{y}.png`).
The app sends its session bearer token; the Stadia API key stays server-side.
When there is no token or the proxy probe fails, the app also uses OpenStreetMap
Standard. The former CARTO fallback now returns “API key required” tiles, even
though the HTTP response is successful.

**Known backend issue** — `GET /maps/stadia/resource/...@2x.png` answers **500**
sporadically (13 of roughly 30 tiles in one measured session, each failure a
black hole in the map), while Stadia serves the identical URL with 200 (6/6
repeats). The app therefore requests plain 256 px tiles and retries 5xx twice via
`RetryClient`; a full session after that change logged **zero** tile failures.
Fixing it server-side would restore `@2x` sharpness on high-DPI phones.
