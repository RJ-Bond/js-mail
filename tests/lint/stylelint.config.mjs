// stylelint для app.css: только ошибки (опечатки, неизвестные свойства и единицы, дубли в одном правиле),
// без требований к оформлению. Повторы классов с разной раскладкой ловит css-dup.mjs.
export default {
  rules: {
    "color-no-invalid-hex": true, "function-calc-no-unspaced-operator": true, "unit-no-unknown": true,
    "property-no-unknown": [true, { ignoreProperties: ["/^-webkit-/"] }], "declaration-block-no-duplicate-properties": [true, { ignore: ["consecutive-duplicates-with-different-values", "consecutive-duplicates-with-different-syntaxes"] }],
    "declaration-block-no-shorthand-property-overrides": true, "block-no-empty": true, "string-no-newline": true, "selector-pseudo-class-no-unknown": true,
    "selector-pseudo-element-no-unknown": true, "selector-type-no-unknown": [true, { ignore: ["custom-elements"] }], "media-feature-name-no-unknown": true,
    "at-rule-no-unknown": true, "no-invalid-double-slash-comments": true, "keyframe-declaration-no-important": true, "annotation-no-unknown": true,
    "function-linear-gradient-no-nonstandard-direction": true, "no-duplicate-at-import-rules": true,
  },
};
