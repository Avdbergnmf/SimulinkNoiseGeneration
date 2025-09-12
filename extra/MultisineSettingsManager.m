%% Updated Manager Class
classdef MultisineSettingsManager < handle
    properties
        freqRange; % Frequency range [min_freq, max_freq]
        gain;      % Gain value
        generator; % Noise generator class
    end
    
    methods
        function obj = MultisineSettingsManager()
            % Initialize with defaults
            obj.freqRange = [0.01, 0.5];
            obj.gain = 1;
            obj.generator = MultisineNoise1D();
        end
        
        function setSettings(obj, minFreq, maxFreq, gain)
            % Update settings based on manual input
            obj.freqRange = [minFreq, maxFreq];
            obj.gain = gain;
        end
        
        function initialize(obj, phaseRange, numWaves, ampRange, seed)
            % Initialize the generator
            obj.generator.seed = seed;
            obj.generator.phaseRange = phaseRange;
            obj.generator.freqRange = obj.freqRange;
            obj.generator.numWaves = numWaves;
            obj.generator.ampRange = ampRange;
            obj.generator.gain = obj.gain;
            
            % Precompute the min and max on the host PC
            obj.generator = obj.generator.initWaves(false);
        end
        
        function plot(obj, duration, Ts)
            % Plot the signal
            time = 0:Ts:duration;
            signal = obj.generator.generateSignal(time, true);
            figure;
            plot(time, signal, 'LineWidth', 1.5);
            title('1D Multisine Noise');
            xlabel('Time (seconds)');
            ylabel('Value');
            grid on;
        end
    end
end
