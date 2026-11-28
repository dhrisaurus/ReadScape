---
name: "ReadScape"
description: "Hand-drawn fantasy botanical reading journal and personal library system with warm parchment surfaces, forest greens, ink browns, and literary editorial typography."
---

## Overview

ReadScape is an intimate, handcrafted personal library that feels like a quiet woodland reading room bathed in **afternoon golden hour** sunlight. Real book covers occupy 70% of the visual weight, framed by 20% sunlit parchment editorial typography and 10% fantasy forest magic—natural woodland foliage, ferns, mossy branches, and warm golden fairy lights drifting through dappled afternoon light.

- **Brand Personality:** Enchanted, sunlit, intimate, handcrafted, woodland, literary.
- **Target Audience:** Thoughtful readers who want a quiet, personal bookshelf to track what they read, keep notes and quotes, and discover similar books on demand.
- **Visual Direction:** Afternoon golden-hour parchment and sunlit ivory surfaces (`#F6ECD4`, `#FDF8EC`) warmed by soft honey-gold light (`#F5DFAF`), paired with deep woodland greens (`#23422E`, `#182C1F`), bark brown (`#2E251D`), warm timber (`#6E4E34`), and glowing amber gold (`#D99B38`). Strictly avoids SaaS dashboards, generic rounded-card grids, neon gradients, glassmorphism, and marketing hero copy.

## Colors

The palette evokes an enchanted forest at **afternoon golden hour**. Sunlit parchment (`#F6ECD4`) and warm ivory (`#FDF8EC`) form the paper ground, gently warmed by golden-hour honey (`#F5DFAF`) and deep woodland green (`#23422E`) for primary actions. Glowing amber gold (`#D99B38`) illuminates fairy lights, star ratings, and favourites.

- **Primary (`#23422E` / Deep Forest `#182C1F`):** Primary action buttons, active filters, and woodland ink accents.
- **Surfaces (`#F6ECD4` Sunlit Parchment, `#FDF8EC` Warm Ivory):** Golden-hour paper ground and raised journal sheet surfaces.
- **Text (`#2E251D` Ink Brown, `#6E4E34` Warm Timber):** Primary literary ink and secondary metadata ink.
- **Accents (`#D99B38` Golden Hour Amber, `#687D52` Moss):** Fairy-light glows, interactive star ratings, and woodland moss tones.

```yaml
colors:
  parchment: "#F6ECD4"
  warm-ivory: "#FDF8EC"
  forest-green: "#23422E"
  deep-forest: "#182C1F"
  moss: "#687D52"
  ink-brown: "#2E251D"
  warm-timber: "#6E4E34"
  antique-gold: "#D99B38"
  golden-hour-glow: "#F5DFAF"
  primary-10: "#012112"
  primary-20: "#173626"
  primary-30: "#2E4D3C"
  primary-80: "#ACCFB8"
  primary-90: "#C7EBD3"
  primary-95: "#D5F9E1"
  secondary-30: "#394C2A"
  secondary-80: "#B7CEA2"
  secondary-90: "#D2EABC"
  tertiary-40: "#7B5815"
  tertiary-80: "#EFBF73"
  tertiary-95: "#FFEEDA"
  neutral-30: "#5F4028"
  neutral-80: "#EABE9E"
  neutral-90: "#FFDCC4"
  light:
    primary: "#23422E"
    on-primary: "#FDF8EC"
    primary-container: "#D5F9E1"
    on-primary-container: "#182C1F"
    secondary: "#687D52"
    on-secondary: "#FFFFFE"
    secondary-container: "#E1F8CA"
    on-secondary-container: "#233516"
    tertiary: "#7B5815"
    on-tertiary: "#FDF8EC"
    tertiary-container: "#FFEEDA"
    on-tertiary-container: "#432C00"
    surface: "#F6ECD4"
    surface-dim: "#EADBC0"
    surface-bright: "#FDF8EC"
    surface-container-lowest: "#FDF8EC"
    surface-container-low: "#F8F0DC"
    surface-container: "#F0E3C6"
    surface-container-high: "#E7D7B5"
    on-surface: "#2E251D"
    on-surface-variant: "#5F4028"
    outline: "#6E4E34"
    outline-variant: "#CBB894"
    error: "#93000A"
    on-error: "#FDF8EC"
```

## Typography

Typography pairs **Cormorant**, an old-style Garalde literary serif for the ReadScape wordmark, book titles, and journal section headings, with **Lato**, a warm humanist sans-serif for interface controls, filters, dates, and personal notes. **Spline Sans Mono** handles ISBNs, publication years, and page numbers with `tabular-nums`.

```yaml
typography:
  display-lg:
    fontFamily: "Cormorant"
    fontSize: 40px
    fontWeight: 600
    lineHeight: 46px
    letterSpacing: -0.5px
  display-lg-mobile:
    fontFamily: "Cormorant"
    fontSize: 30px
    fontWeight: 600
    lineHeight: 36px
    letterSpacing: -0.25px
  headline-lg:
    fontFamily: "Cormorant"
    fontSize: 32px
    fontWeight: 600
    lineHeight: 38px
    letterSpacing: -0.25px
  headline-md:
    fontFamily: "Cormorant"
    fontSize: 24px
    fontWeight: 600
    lineHeight: 30px
    letterSpacing: 0px
  headline-sm:
    fontFamily: "Cormorant"
    fontSize: 20px
    fontWeight: 600
    lineHeight: 26px
    letterSpacing: 0px
  title-lg:
    fontFamily: "Cormorant"
    fontSize: 18px
    fontWeight: 600
    lineHeight: 24px
    letterSpacing: 0px
  title-md:
    fontFamily: "Lato"
    fontSize: 15px
    fontWeight: 700
    lineHeight: 22px
    letterSpacing: 0.1px
  body-lg:
    fontFamily: "Lato"
    fontSize: 16px
    fontWeight: 400
    lineHeight: 26px
    letterSpacing: 0px
  body-md:
    fontFamily: "Lato"
    fontSize: 14px
    fontWeight: 400
    lineHeight: 22px
    letterSpacing: 0.1px
  body-sm:
    fontFamily: "Lato"
    fontSize: 12px
    fontWeight: 400
    lineHeight: 18px
    letterSpacing: 0.2px
  label-lg:
    fontFamily: "Lato"
    fontSize: 14px
    fontWeight: 600
    lineHeight: 20px
    letterSpacing: 0.2px
  label-md:
    fontFamily: "Lato"
    fontSize: 12px
    fontWeight: 600
    lineHeight: 16px
    letterSpacing: 0.3px
  label-sm:
    fontFamily: "Lato"
    fontSize: 11px
    fontWeight: 600
    lineHeight: 14px
    letterSpacing: 0.4px
  mono-sm:
    fontFamily: "Spline Sans Mono"
    fontSize: 12px
    fontWeight: 400
    lineHeight: 18px
    letterSpacing: 0px
```

## Layout & Spacing

ReadScape uses a generous, uncluttered editorial grid on parchment (`max-w-7xl` / `1280px` centered container with `24px`–`48px` page margins). The bookshelf grid displays 5–6 book covers per row on desktop (`1280px+`), 3–4 on tablet (`768px`), and 2–3 on mobile (`375px`). Book covers sit directly on the parchment without enclosing rectangular card boxes.

```yaml
spacing:
  xs: 4px
  sm: 8px
  md: 16px
  lg: 24px
  xl: 32px
  2xl: 48px
  3xl: 64px
```

## Elevation & Depth

Depth comes from **tonal paper layering** and **tactile book shadows** rather than heavy drop shadows or glassmorphism.
- Book covers cast a soft, warm ink-tinted shadow (`0 10px 24px -6px rgba(51, 43, 35, 0.24), 0 2px 6px rgba(51, 43, 35, 0.12)`) with a subtle spine crease and 4–6px lift on hover.
- Journal sheets, detail panels, and dialogs use warm ivory (`#FCF8EE`) with a hairline `outline-variant` (`#C9B99B`) border.
- **No** backdrop blur, **no** glassmorphism, **no** neon glows.

## Shapes

Restrained, bookish corners: book covers use crisp `2px`–`4px` corners like real hardcovers and paperbacks. Controls, dropdowns, and journal panels use soft `6px`–`8px` corners.

```yaml
rounded:
  none: 0px
  xs: 2px
  sm: 4px
  DEFAULT: 6px
  md: 8px
  lg: 12px
  full: 9999px
```

## Motion & Micro-interaction

Motion is restrained and atmospheric: book covers rise `4px`–`6px` on hover, favourite hearts and star ratings transition cleanly, and recommendation results reveal gently only after user request. Fairy lights along the botanical vine hold a tiny, warm, steady amber glow without flashing or bouncing.

```yaml
motion:
  book-hover:
    duration: 200ms
    delay: 0ms
    timingFunction: cubic-bezier(0.2, 0, 0, 1)
  state-change:
    duration: 120ms
    delay: 0ms
    timingFunction: ease-out
  surface-enter:
    duration: 240ms
    delay: 0ms
    timingFunction: cubic-bezier(0.2, 0, 0, 1)
```

## Voice & Content Strategy

Copy is quiet, literary, and utilitarian—never marketing fluff or AI buzzwords.
- **Headings:** Simple and direct (`My Library`, `Notes`, `Quotes`, `Add Book`). Never use phrases like "Enter your reading universe" or "Where stories become memories".
- **Controls & Statuses:** Exact status labels: `Want to Read`, `Reading`, `Finished`, `Abandoned`.
- **Actions:** `Add Book`, `Recommend Similar Books`, `Save Note`, `Add Quote`, `Create tag`.
- **Anti-patterns:** No "Key Lessons" feature, no Discover tab, no homepage recommendations carousel.

## Components

Component implementations live as individual HTML sticker sheet files in
`components/`. Each file contains the canonical, styled HTML components with
`<!-- COMPONENT: name -->` comment markers. Read each file before use.

- **Button** → `@components/button.html` — `button-primary`, `button-icon`, `button-with-icon`
- **Input Field** → `@components/input-field.html` — `input-field-text`, `input-field-icon`
- **Modal** → `@components/modal.html` — `modal-standard`, `modal-alert`, `modal-drawer`
- **Typography** → `@components/typography.html` — `typography-display`, `typography-body`, `typography-label`
