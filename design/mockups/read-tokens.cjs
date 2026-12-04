// Reads design/tokens.css into { dark, light } for the mock-ups: the dark values, then the light theme's.
// The contrast-theme block after them is left out: it names Windows' own colours, not the kit's.
module.exports = function readTokens(css) {
  const vars = (block) => Object.fromEntries([...block.matchAll(/(--[\w-]+):\s*([^;]+);/g)].map((m) => [m[1], m[2].trim()]));
  const [rootPart, rest] = css.split('@media (prefers-color-scheme: light)');
  const lightPart = (rest || '').split('@media (forced-colors')[0];
  return { dark: vars(rootPart), light: vars(lightPart) };
};
