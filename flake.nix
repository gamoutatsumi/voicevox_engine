{
  inputs = {
    # keep-sorted start block=yes
    flake-checker = {
      url = "github:DeterminateSystems/flake-checker";
      inputs = {
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs = {
        nixpkgs-lib = {
          follows = "nixpkgs";
        };
      };
    };
    nixpkgs = {
      url = "github:NixOS/nixpkgs/nixos-unstable";
    };
    pyproject-build-systems = {
      url = "github:pyproject-nix/build-system-pkgs";
      inputs = {
        pyproject-nix.follows = "pyproject-nix";
        uv2nix = {
          follows = "uv2nix";
        };
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    pyproject-nix = {
      url = "github:pyproject-nix/pyproject.nix";
      inputs = {
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    systems = {
      url = "github:nix-systems/default";
    };
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs = {
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    uv2nix = {
      url = "github:pyproject-nix/uv2nix";
      inputs = {
        pyproject-nix = {
          follows = "pyproject-nix";
        };
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    # keep-sorted end
  };

  outputs =
    {
      self,
      flake-parts,
      systems,
      ...
    }@inputs:
    flake-parts.lib.mkFlake { inherit inputs; } (
      {
        inputs,
        ...
      }:
      {
        systems = import systems;
        imports = [
          flake-parts.flakeModules.easyOverlay
          inputs.treefmt-nix.flakeModule
        ];

        perSystem =
          {
            pkgs,
            config,
            lib,
            ...
          }:
          let

            treefmtBuild = config.treefmt.build;
            workspace = inputs.uv2nix.lib.workspace.loadWorkspace { workspaceRoot = ./.; };
            overlay = workspace.mkPyprojectOverlay {
              sourcePreference = "wheel";
            };

            editableOverlay = workspace.mkEditablePyprojectOverlay {
              root = "$REPO_ROOT";
            };

            pythonSet =
              let
                python = lib.head (
                  inputs.pyproject-nix.lib.util.filterPythonInterpreters {
                    inherit (workspace) requires-python;
                    inherit (pkgs) pythonInterpreters;
                  }
                );
              in
              (pkgs.callPackage inputs.pyproject-nix.build.packages {
                inherit python;
              }).overrideScope
                (
                  lib.composeManyExtensions [
                    inputs.pyproject-build-systems.overlays.wheel
                    overlay
                  ]
                );

            devVirtualenv = (pythonSet.overrideScope editableOverlay).mkVirtualEnv "voicevox-engine-dev-env" workspace.deps.all;

            runtimeVirtualenv = pythonSet.mkVirtualEnv "voicevox-engine-env" workspace.deps.default;

            openJtalkDic = pkgs.fetchzip {
              url = "https://github.com/r9y9/open_jtalk/releases/download/v1.11.1/open_jtalk_dic_utf_8-1.11.tar.gz";
              hash = "sha256-+6cHKujNEzmJbpN9Uan6kZKsPdwxRRzT3ZazDnCNi3s=";
            };

            voicevox-engine = pkgs.writeShellApplication {
              name = "voicevox-engine";
              text = ''
                export LD_LIBRARY_PATH="${
                  lib.makeLibraryPath [ pkgs.libsndfile ]
                }''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
                export OPEN_JTALK_DICT_DIR="${openJtalkDic}"
                if [[ "$*" != *--voicevox_dir* && "$*" != *--voicelib_dir* ]]; then
                  set -- --enable_mock "$@"
                fi
                exec "${runtimeVirtualenv}/bin/python" "${self.outPath}/run.py" "$@"
              '';
            };
          in
          {
            packages = {
              inherit voicevox-engine;
              default = voicevox-engine;
            };
            apps.default = {
              type = "app";
              program = lib.getExe voicevox-engine;
            };
            devShells = {
              default = pkgs.mkShell {
                PFPATH = "${
                  pkgs.buildEnv {
                    name = "zsh-comp";
                    paths = config.devShells.default.nativeBuildInputs;
                    pathsToLink = [ "/share/zsh" ];
                  }
                }/share/zsh/site-functions";
                UV_PYTHON_DOWNLOADS = "never";
                packages =
                  (with pkgs; [
                    uv
                  ])
                  ++ [ devVirtualenv ];
                inputsFrom = [
                  treefmtBuild.devShell
                ];
              };
            };
            formatter = treefmtBuild.wrapper;
            treefmt = {
              projectRootFile = "flake.nix";
              flakeCheck = false;
              programs = {
                # keep-sorted start block=yes
                deadnix = {
                  enable = true;
                };
                keep-sorted = {
                  enable = true;
                };
                nixfmt = {
                  enable = true;
                };
                statix = {
                  enable = true;
                };
                # keep-sorted end
              };
            };
          };
      }
    );
}
