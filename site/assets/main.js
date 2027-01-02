(function () {
  function copyText(text) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      return navigator.clipboard.writeText(text);
    }
    return Promise.reject(new Error("clipboard unavailable"));
  }

  document.querySelectorAll("[data-copy]").forEach(function (button) {
    button.addEventListener("click", function () {
      var target = document.getElementById(button.getAttribute("data-copy"));
      if (!target) return;
      var text = target.textContent.trim();
      copyText(text).then(
        function () {
          var previous = button.textContent;
          button.textContent = "Copied";
          window.setTimeout(function () {
            button.textContent = previous;
          }, 1600);
        },
        function () {
          button.textContent = "Copy failed";
        }
      );
    });
  });
})();
