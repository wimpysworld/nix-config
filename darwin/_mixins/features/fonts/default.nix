{ pkgs, ... }:
{
  fonts = {
    packages = with pkgs; [
      bw-fusiona-font
      corefonts
      fira
      font-awesome
      lato
      liberation_ttf
      nerd-fonts.fira-code
      nerd-fonts.fira-mono
      nerd-fonts.space-mono
      nerd-fonts.symbols-only
      noto-fonts-color-emoji
      noto-fonts-monochrome-emoji
      # Symbol and maths fallback; replaces Symbola with maintained fonts.
      (noto-fonts.override {
        variants = [
          "NotoSansSymbols"
          "NotoSansSymbols2"
          "NotoSansMath"
        ];
      })
      source-serif
      work-sans
      bebas-neue-2014-font
      bebas-neue-pro-font
      bebas-neue-rounded-font
      bebas-neue-semi-rounded-font
      boycott-font
      commodore-64-pixelized-font
      digital-7-font
      dirty-ego-font
      fixedsys-core-font
      fixedsys-excelsior-font
      impact-label-font
      merriweather
      mocha-mattari-font
      poppins-font
      spaceport-2006-font
      ubuntu-classic
      unscii
      zx-spectrum-7-font
    ];
  };
}
