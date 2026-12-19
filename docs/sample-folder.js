const files = {
  md: {
    alt: "Release checklist open in RelayBar. First launch is marked Not run yet.",
    next: "First launch is still untested. Try leaving a comment →",
    href: "./browse-remote-files-ssh/#comment"
  },
  html: {
    alt: "Weekly HTML summary with Shipped, In progress and Blocked columns.",
    next: "When does a report need a tunnel? →",
    href: "./blog/report-or-dashboard/"
  },
  png: {
    alt: "A lagoon image with its prompt, seed and JSON sidecar.",
    next: "Find a PNG and keep its sidecar →",
    href: "./blog/which-png/"
  }
};

const choices = document.querySelectorAll(".picker a");
const preview = document.getElementById("preview");
const fullSize = document.getElementById("full-size");
const nextStep = document.getElementById("sample-step");

function selectFile(choice) {
  const file = files[choice.dataset.file];
  for (const link of choices) {
    link.setAttribute("aria-current", String(link === choice));
  }
  preview.src = choice.href;
  preview.alt = file.alt;
  fullSize.href = choice.href;
  nextStep.href = file.href;
  nextStep.textContent = file.next;
}

for (const choice of choices) {
  choice.addEventListener("click", event => {
    if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    selectFile(choice);
  });
}
selectFile(choices[0]);
