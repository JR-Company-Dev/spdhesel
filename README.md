# SPD Hesel-Holtland · Astro

Vorbereiteter Import, noch ohne Originaldaten. Start.command startet auf dem Mac den Erstimport, installiert Astro mit npm, baut die statischen Seiten und öffnet die lokale Vorschau. Voraussetzungen sind Node 22.12+ oder 24, npm, curl und Ruby mit Nokogiri (HTML5). Die Website und das npm-Register müssen erreichbar sein.

Alternativ im Projektordner mit einem statischen HTML-Export samt Ordnerstruktur und index.html starten.

    EXPORT="/Pfad/zum/Export" npm run import
    npm install
    npm run build
    npm run preview -- --open

Für die Bearbeitung npm run dev verwenden. Die Zuordnung von URLs zu JSON-Dateien steht in content/routes.json. Die Startseite liegt nach dem Import in content/start.json. Erneute Importe überschreiben Änderungen an den importierten Dateien. Vorher sichern.

## Grenzen

Der Import folgt bis zu 600 intern verlinkten HTML-Adressen ab der Startseite. Er übernimmt HTML, Styles, Skripte und referenzierte lokale Medien. Die Astro-Route rendert die importierten HTML-Fragmente direkt. Nur vertrauenswürdige Exporte verwenden. Externe Dienste und Formularziele können weiter auf das Original zugreifen. Keine Testnachrichten abschicken. TYPO3, Redaktion, Suche und serverseitige Formularverarbeitung werden nicht migriert.

Vor Veröffentlichung content/report.json auf Fehler und offene URLs prüfen. Dynamisch geladene Inhalte, Skriptpfade, Weiterleitungen, nicht verlinkte Seiten und URLs mit Parametern gesondert prüfen. Desktop- und Mobilansicht am Original vergleichen. npm test prüft nur den Import mit Testdaten. Kein automatisches Deployment.
