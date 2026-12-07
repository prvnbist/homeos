// Config for `vp dlx @vite-pwa/assets-generator`, which turns public/icon.svg into the PWA
// icons. Same sizes as its "minimal-2023" preset, but the maskable and Apple icons have no
// padding: icon.svg is already full-bleed green with the "H" inside the maskable safe zone,
// and Android and iOS shape those icons themselves.
export default {
  headLinkOptions: { preset: "2023" },
  preset: {
    transparent: { sizes: [64, 192, 512], favicons: [[48, "favicon.ico"]] },
    maskable: { sizes: [512], padding: 0 },
    apple: { sizes: [180], padding: 0 },
  },
  images: ["public/icon.svg"],
};
