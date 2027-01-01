{ lib }:
let
  inherit (lib) types mkOption;

  coercedToList = t: types.coercedTo t (x: [ x ]) (types.listOf t);

  option = mkOption {
    description = ''
      The time at which to schedule a job. Cannot be combined with `namespace`.

      Each subattribute represents an equality, all of which will hold at the next planned time. The time zone is UTC.

      NixBot picks a stable minute from the job name when `minute` is omitted.
      An omitted `hour` matches every hour.

      See the `on.schedule.*` options below for details.
    '';
    inherit type;
    default = null;
  };

  type = types.nullOr (types.submodule module);

  module = {
    _file = ./on-schedule.nix;
    options = {
      minute = mkOption {
        type = types.nullOr (types.ints.between 0 59);
        default = null;
        description = ''
          An optional integer representing the minute mark at which a job should be created.

          With `null`, NixBot picks a stable minute from the job name.
        '';
      };
      hour = mkOption {
        type = types.nullOr (coercedToList (types.ints.between 0 23));
        default = null;
        description = ''
          One UTC hour or a list of UTC hours at which the job should run.

          The default value `null` matches every hour.
        '';
      };
      dayOfWeek = mkOption {
        type = types.nullOr (
          coercedToList (
            types.enum [
              "Mon"
              "Tue"
              "Wed"
              "Thu"
              "Fri"
              "Sat"
              "Sun"
            ]
          )
        );
        default = null;
        description = ''
          An optional list of week days during which to create a job.

          The default value `null` represents all days.
        '';
      };
      dayOfMonth = mkOption {
        type = types.nullOr (coercedToList (types.ints.between 1 31));
        default = null;
        description = ''
          One day of the month or a list of days from 1 to 31.

          The default value `null` matches every day.
        '';
      };
    };
  };

in
{
  inherit option type module;
}
