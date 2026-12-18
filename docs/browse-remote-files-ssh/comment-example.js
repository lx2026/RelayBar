// This exercise stays in the page. It uses the same selected passage each time.
const editor = document.getElementById("note-editor");
const form = document.getElementById("note-form");
const note = document.getElementById("note-text");
const saved = document.getElementById("saved-note");

form.hidden = false;
editor.addEventListener("toggle", () => {
  if (editor.open) note.focus();
});
form.addEventListener("submit", (event) => {
  event.preventDefault();
  const message = note.value.trim();
  if (!message) {
    note.focus();
    return;
  }
  saved.textContent = "Saved on this page: " + message;
  editor.open = false;
  editor.querySelector("summary").focus();
});
