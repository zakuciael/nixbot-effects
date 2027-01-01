# nix-unit tests for the herculesCI output and its helpers.
{ inputs, lib, ... }:
let
  inherit (import ../flake-module/hercules-ci-lib.nix { inherit lib; })
    runIf
    mkOutputs
    normalizeAfter
    withEventWhen
    ;

  # Stand-in for an effect derivation; only `inputDerivation` matters for runIf.
  mkEffect = name: after: when: {
    type = "derivation";
    inherit name;
    inputDerivation = {
      inherit name;
      outPath = "/nix/store/fake-${name}";
    };
    passthru = {
      inherit after when;
      lock = null;
    };
    inherit after when;
  };

  effectA = mkEffect "a" [ ] { };
  effectB = mkEffect "b" [ ] { };
  effectC = mkEffect "c" [ ] { };
  effectWithShortAfter = mkEffect "dep" [ "deploy" ] { };
  effectWithFullAfter = mkEffect "dep" [
    [
      "deploy"
      "default"
    ]
  ] { };
  effectWithWhen = mkEffect "gated" [ ] { permission = "write"; };
  effectWithAfter = mkEffect "ordered" [ "other" ] { };

  nullEvents = {
    pull_request = null;
    comment = null;
    pull_request_closed = null;
    build_finished = null;
  };

  evaluate =
    module: branch:
    let
      flake = inputs.flake-parts.lib.mkFlake { inherit inputs; } {
        imports = [ inputs.self.flakeModule ];
        systems = [ ];
        nixbot-effects = module;
      };
    in
    flake.herculesCI {
      primaryRepo = {
        inherit branch;
        ref = "refs/heads/${branch}";
        rev = "abcdef1234";
        shortRev = "abcdef1";
      };
    };

  grouped = evaluate (
    { effects, ... }: {
      jobs = {
        web = {
          namespace = "deploy";
          on.push.branches = "main";
          effect = effects.mkEffect { after = [ "deploy.db" ]; };
        };
        db = {
          namespace = "deploy";
          on.push = true;
          effect = effects.mkEffect { name = "custom-db"; };
        };
        plan = {
          namespace = "deploy";
          on.comment.commands = "plan";
          effect = effects.mkEffect { };
        };
        notify = {
          namespace = "deploy";
          on.comment.commands = "notify";
          effect = effects.mkEffect { };
        };
        report = {
          on.comment = true;
          effect = effects.mkEffect { };
        };
      };
    }
  );

  conflicting =
    on:
    evaluate {
      jobs = {
        deploy = {
          inherit on;
          effect = effectA;
        };
        web = {
          namespace = "deploy";
          on.push = true;
          effect = effectB;
        };
      };
    } "main";
in
{
  perSystem.nix-unit.tests.hercules-ci = {
    testNamespacedPushFilters =
      let
        main = (grouped "main").onPush.deploy.outputs.effects;
        other = (grouped "other").onPush.deploy.outputs.effects;
      in
      {
        expr = {
          names = builtins.attrNames main;
          inherit (main.web.run) name after;
          gated = other.web ? dependencies;
          ungated = other.db.run.name;
        };
        expected = {
          names = [
            "db"
            "web"
          ];
          name = "web";
          after = [
            [
              "deploy"
              "db"
            ]
          ];
          gated = true;
          ungated = "custom-db";
        };
      };

    testNamespacedEventFilters =
      let
        inherit ((grouped "main").onEvent) comment;
      in
      {
        expr = {
          deploy = lib.mapAttrs (_: effect: effect.when.commands) comment.deploy;
          report = comment.report.name;
        };
        expected = {
          deploy = {
            plan = [ "plan" ];
            notify = [ "notify" ];
          };
          report = "report";
        };
      };

    testScheduledJobsRejectNamespace =
      let
        accepts =
          push:
          let
            out = evaluate {
              jobs = {
                build = {
                  on.push = true;
                  effect = effectB;
                };
                web = {
                  namespace = "deploy";
                  on = {
                    inherit push;
                    schedule.hour = 6;
                  };
                  effect = effectA;
                };
              };
            } "main";
          in
          # No output may be returned, even before selecting a trigger.
          (builtins.tryEval out).success;
      in
      {
        expr = {
          schedule = accepts null;
          both = accepts true;
        };
        expected = {
          schedule = false;
          both = false;
        };
      };

    testJobNameConflictsWithNamespace = {
      # Reject the entire configuration before any trigger output is selected.
      expr = {
        push =
          (builtins.tryEval (conflicting {
            push = true;
          })).success;
        schedule =
          (builtins.tryEval (conflicting {
            schedule.hour = 6;
          })).success;
      };
      expected = {
        push = false;
        schedule = false;
      };
    };

    # --- runIf ---

    testRunIfTrue = {
      expr = runIf true effectA;
      expected = {
        run = effectA;
      };
    };

    testRunIfFalse = {
      expr = runIf false effectA;
      expected = {
        dependencies = effectA.inputDerivation // {
          isEffect = false;
          buildDependenciesOnly = true;
        };
      };
    };

    # --- normalizeAfter ---

    testNormalizeAfterMixedPaths = {
      expr = normalizeAfter [
        "deploy"
        "deploy.web"
        [
          "other"
          "default"
        ]
      ];
      expected = [
        [
          "deploy"
          "default"
        ]
        [
          "deploy"
          "web"
        ]
        [
          "other"
          "default"
        ]
      ];
    };

    # --- mkOutputs ---

    testMkOutputsRoutesPushAndSchedule = {
      expr = mkOutputs {
        deploy = {
          on = {
            push = true;
            schedule = null;
          }
          // nullEvents;
          effect = effectA;
        };
        flake-update = {
          on = {
            push = null;
            schedule = {
              hour = [ 0 ];
              dayOfWeek = [ "Sun" ];
            };
          }
          // nullEvents;
          effect = effectB;
        };
      };
      expected = {
        onPush = {
          deploy = {
            outputs.effects = {
              default = {
                run = effectA;
              };
            };
          };
        };
        onSchedule = {
          flake-update = {
            when = {
              hour = [ 0 ];
              dayOfWeek = [ "Sun" ];
            };
            outputs.effects = {
              default = effectB;
            };
          };
        };
        onEvent = { };
      };
    };

    testMkOutputsKeepsFalsePushAsDependencies = {
      expr = mkOutputs {
        gated = {
          on = {
            push = false;
            schedule = null;
          }
          // nullEvents;
          effect = effectC;
        };
      };
      expected = {
        onPush = {
          gated = {
            outputs.effects = {
              default = {
                dependencies = effectC.inputDerivation // {
                  isEffect = false;
                  buildDependenciesOnly = true;
                };
              };
            };
          };
        };
        onSchedule = { };
        onEvent = { };
      };
    };

    testMkOutputsOmitsNullTriggers = {
      expr = mkOutputs {
        idle = {
          on = {
            push = null;
            schedule = null;
          }
          // nullEvents;
          effect = effectA;
        };
      };
      expected = {
        onPush = { };
        onSchedule = { };
        onEvent = { };
      };
    };

    testMkOutputsBothTriggers = {
      expr = mkOutputs {
        dual = {
          on = {
            push = true;
            schedule = {
              minute = 15;
            };
          }
          // nullEvents;
          effect = effectA;
        };
      };
      expected = {
        onPush = {
          dual = {
            outputs.effects = {
              default = {
                run = effectA;
              };
            };
          };
        };
        onSchedule = {
          dual = {
            when = {
              minute = 15;
            };
            outputs.effects = {
              default = effectA;
            };
          };
        };
        onEvent = { };
      };
    };

    testMkOutputsNormalizesAfter = {
      expr = {
        short =
          (mkOutputs {
            work = {
              on = {
                push = true;
                schedule = null;
              }
              // nullEvents;
              effect = effectWithShortAfter;
            };
          }).onPush.work.outputs.effects.default.run.after;
        full =
          (mkOutputs {
            work = {
              on = {
                push = true;
                schedule = null;
              }
              // nullEvents;
              effect = effectWithFullAfter;
            };
          }).onPush.work.outputs.effects.default.run.after;
      };
      expected = {
        short = [
          [
            "deploy"
            "default"
          ]
        ];
        full = [
          [
            "deploy"
            "default"
          ]
        ];
      };
    };

    testMkOutputsOnEvent = {
      expr =
        let
          out = mkOutputs {
            plan = {
              on = {
                push = null;
                schedule = null;
                pull_request = {
                  permission = "write";
                  labels = [ "preview" ];
                  branches = null;
                  status = null;
                  modified = null;
                };
                comment = {
                  commands = [ "plan" ];
                  permission = "write";
                  branches = null;
                  status = null;
                  labels = null;
                  modified = null;
                };
                pull_request_closed = null;
                build_finished = null;
              };
              effect = effectA;
            };
            broke = {
              on = {
                push = null;
                schedule = null;
                pull_request = null;
                comment = null;
                pull_request_closed = null;
                build_finished = {
                  transition = "broke";
                  branches = [ "main" ];
                  permission = null;
                  status = null;
                };
              };
              effect = effectB;
            };
          };
        in
        {
          planPrWhen = out.onEvent.pull_request.plan.when;
          planCommentWhen = out.onEvent.comment.plan.when;
          brokeWhen = out.onEvent.build_finished.broke.when;
          noClosed = out.onEvent ? pull_request_closed;
        };
      expected = {
        planPrWhen = {
          permission = "write";
          labels = [ "preview" ];
        };
        planCommentWhen = {
          commands = [ "plan" ];
          permission = "write";
        };
        brokeWhen = {
          transition = "broke";
          branches = [ "main" ];
        };
        noClosed = false;
      };
    };

    testWithEventWhenRejectsExistingWhen = {
      expr = (builtins.tryEval (withEventWhen "plan" "pull_request" { } effectWithWhen)).success;
      expected = false;
    };

    testWithEventWhenRejectsAfter = {
      expr = (builtins.tryEval (withEventWhen "plan" "pull_request" { } effectWithAfter)).success;
      expected = false;
    };
  };
}
