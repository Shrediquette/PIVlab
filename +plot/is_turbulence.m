function yes = is_turbulence(id)
%IS_TURBULENCE true if a derived parameter (number id of plot.derivative_calc) belongs to the turbulence
%   statistics (plot.turbulence_quantities).
quantities=plot.turbulence_quantities(true);
yes=any([quantities.id]==id);
end
