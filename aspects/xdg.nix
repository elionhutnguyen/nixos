# aspects/xdg.nix
# Aspect: User XDG directory hygiene without breaking Wine, GTK, wget, or Trash
_: {
  den.aspects.xdg = {
    homeManager =
      { config, lib, ... }:
      let
        unusedXdgDir = "${config.xdg.dataHome}/xdg-unused";
        mkAssoc = desktop: mimes: lib.genAttrs mimes (_: desktop);
      in
      {
        xdg = {
          enable = true;
          configFile."mimeapps.list".force = true;
          desktopEntries = {
            yazi-ghostty = {
              name = "Yazi (Ghostty)";
              exec = "ghostty -e yazi %f";
              terminal = false;
              noDisplay = true;
              mimeType = [ "inode/directory" ];
            };
            nvim-ghostty = {
              name = "Neovim (Ghostty)";
              exec = "ghostty -e nvim %f";
              terminal = false;
              noDisplay = true;
              mimeType = [
                "text/plain"
                "text/markdown"
                "application/json"
              ];
            };
          };
          mimeApps = {
            enable = true;
            defaultApplications =
              mkAssoc "brave-origin.desktop" [
                "text/html"
                "application/xhtml+xml"
                "x-scheme-handler/http"
                "x-scheme-handler/https"
                "x-scheme-handler/about"
                "x-scheme-handler/unknown"
              ]
              // mkAssoc "sioyek.desktop" [
                "application/pdf"
              ]
              // mkAssoc "swayimg.desktop" [
                "image/png"
                "image/jpeg"
                "image/webp"
                "image/gif"
                "image/bmp"
                "image/tiff"
                "image/svg+xml"
                "image/avif"
                "image/heif"
                "application/dicom"
              ]
              // mkAssoc "mpv.desktop" [
                "video/mp4"
                "video/x-matroska"
                "video/webm"
                "video/quicktime"
                "video/x-msvideo"
                "audio/mpeg"
                "audio/flac"
                "audio/ogg"
                "audio/wav"
                "audio/mp4"
                "audio/x-opus+ogg"
              ]
              // mkAssoc "onlyoffice-desktopeditors.desktop" [
                "application/msword"
                "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
                "application/vnd.ms-excel"
                "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
                "application/vnd.ms-powerpoint"
                "application/vnd.openxmlformats-officedocument.presentationml.presentation"
                "application/vnd.oasis.opendocument.text"
                "application/vnd.oasis.opendocument.spreadsheet"
                "application/vnd.oasis.opendocument.presentation"
                "application/rtf"
                "text/rtf"
                "text/csv"
              ]
              // mkAssoc "nvim-ghostty.desktop" [
                "text/plain"
                "text/markdown"
                "application/json"
              ]
              // mkAssoc "yazi-ghostty.desktop" [
                "inode/directory"
              ];
            associations.added =
              mkAssoc "firefox.desktop" [
                "text/html"
                "application/xhtml+xml"
                "x-scheme-handler/http"
                "x-scheme-handler/https"
                "x-scheme-handler/about"
                "x-scheme-handler/unknown"
              ]
              // mkAssoc "code.desktop" [
                "application/rtf"
                "text/rtf"
                "text/csv"
                "text/plain"
                "text/markdown"
                "application/json"
              ];
          };
          userDirs = {
            enable = true;
            createDirectories = false;
            setSessionVariables = false;

            # Keep only lowercase documents, downloads, pictures, and videos in ~
            documents = "${config.home.homeDirectory}/documents";
            download = "${config.home.homeDirectory}/downloads";
            pictures = "${config.home.homeDirectory}/pictures";
            videos = "${config.home.homeDirectory}/videos";

            # Isolate unused XDG dirs in ~/.local/share/xdg-unused so:
            # 1. Browsers/Wine never recreate ~/Desktop, ~/Music, ~/Templates, ~/Public in ~
            # 2. Wine/Faugus and GTK never treat $HOME itself as Desktop or Templates
            desktop = unusedXdgDir;
            music = unusedXdgDir;
            templates = unusedXdgDir;
            publicShare = unusedXdgDir;
          };
        };

        home = {
          preferXdgDirectories = true;

          sessionVariables = {
            NPM_CONFIG_USERCONFIG = "${config.xdg.configHome}/npm/npmrc";
            NODE_REPL_HISTORY = "${config.xdg.stateHome}/node_repl_history";
            CARGO_HOME = "${config.xdg.dataHome}/cargo";
            RUSTUP_HOME = "${config.xdg.dataHome}/rustup";
            GOPATH = "${config.xdg.dataHome}/go";
            GNUPGHOME = "${config.xdg.dataHome}/gnupg";
            CUDA_CACHE_PATH = "${config.xdg.cacheHome}/nv";
            __GL_SHADER_DISK_CACHE_PATH = "${config.xdg.cacheHome}/nv";
            DOTNET_CLI_HOME = "${config.xdg.dataHome}/dotnet";
            DOCKER_CONFIG = "${config.xdg.configHome}/docker";
          };
        };

        systemd.user.tmpfiles.rules = [
          # Ensure lowercase user dirs and required XDG subdirectories exist
          "d %h/documents 0755 - - - -"
          "d %h/downloads 0755 - - - -"
          "d %h/pictures 0755 - - - -"
          "d %h/videos 0755 - - - -"
          "d %h/gdsync 0755 - - - -"
          "d %h/.local/share/xdg-unused 0700 - - - -"
          "d %h/.cache/nv 0755 - - - -"
          "d %h/.config/mango/dms 0755 - - - -"
          "f %h/.config/mango/dms/colors.conf 0644 - - - -"
        ];
      };
  };
}
