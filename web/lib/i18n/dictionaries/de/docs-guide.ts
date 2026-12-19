import type { DocsGuideDict } from "../types";

/**
 * German dictionary for the docs "Getting started" page. Latin script —
 * the reference body typography is kept.
 */
export const docsGuide: DocsGuideDict = {
  metaTitle: "Erste Schritte · Selfactor TUI-Dokumentation",
  metaDescription:
    "Du brauchst die Desktop-App oder die Terminal-App. Installiere eine davon, verbinde ein Modell und starte deine erste Aufgabe. Füge eine Fleet hinzu, wenn du eine Auswahl an Modellen und Rollen zusammenstellen möchtest.",
  bodyClassName: "text-ink-soft leading-relaxed",
  overviewTitle: "Erste Schritte",
  overviewLead:
    "Du brauchst die Desktop-App oder die Terminal-App. Installiere eine davon, verbinde dein Modell und gib Selfactor TUI eine Aufgabe. Die Einrichtung von Fleet ist optional.",
  sessionTitle: "Eine echte Sitzung ansehen",
  sessionLead:
    "Verfolge eine Aufgabe von der ersten Anfrage bis zum fertigen Ergebnis.",
  nextTitle: "Wie geht es weiter",
  sourceNote:
    "Weitere Details findest du im Benutzerhandbuch und bei den Tastenkombinationen in der Dokumentation.",
};

export const docsGuideTerminal: Pick<DocsGuideDict, "metaDescription" | "overviewLead"> = {
  metaDescription:
    "Installiere Selfactor TUI, verbinde ein Modell und starte deine erste Aufgabe. Füge eine Fleet hinzu, wenn du eine Auswahl an Modellen und Rollen zusammenstellen möchtest.",
  overviewLead:
    "Installiere Selfactor TUI, verbinde dein Modell und gib ihm eine Aufgabe. Die Einrichtung von Fleet ist optional.",
};
