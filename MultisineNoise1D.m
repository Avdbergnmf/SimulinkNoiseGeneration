classdef MultisineNoise1D
    properties
        %maxNumWaves = 300; % Change this value to what you expect as the maximum - This is needed for it to compile in the s-function block
        numWaves = 1;             
        freqRange = [0.1, 10]';     
        ampRange = [0.5, 1]';       
        phaseRange = [0, 2*pi]'; 
        seed = 2023;               

        frequencies = zeros(1, 200); % List of frequencies for the sine waves
        amplitudes = zeros(1, 200);  % List of amplitudes for the sine waves
        phases = zeros(1, 200);      % List of phases for the sine waves
        
        sdCalc = 1; % calculated SD given the amplitudes
        
        gain = 1; % flat overall gain for the output
    end

    methods
        function obj = MultisineNoise1D(seed)
            if nargin >= 1
                obj.seed = seed;
            end
            rng(obj.seed); % Set seed for reproducibility
            
            obj.initWaves(false);
        end
        
        function obj = initWaves(obj, randomFreq)
            % Pre-allocate arrays with fixed sizes
            maxNumWaves = length(obj.frequencies);
            obj.frequencies = zeros(1, maxNumWaves);
            obj.amplitudes = zeros(1, maxNumWaves);
            obj.phases = zeros(1, maxNumWaves);

            % Determine the actual number of waves to use
            numWavesToUse = min(obj.numWaves, maxNumWaves);

            % Generate the wave parameters
            rng(obj.seed); % make sure the seed is updated
            if nargin >= 2 && randomFreq
                obj.frequencies(1:numWavesToUse) = (obj.freqRange(2) - obj.freqRange(1)) * rand(1, numWavesToUse) + obj.freqRange(1);
            else
                % Use linspace with a fixed size output
                obj.frequencies(1:numWavesToUse) = linspace(obj.freqRange(1), obj.freqRange(2), numWavesToUse);
            end

            % Generate random amplitudes and phases with a fixed size
            obj.amplitudes(1:numWavesToUse) = (obj.ampRange(2) - obj.ampRange(1)) * rand(1, numWavesToUse) + obj.ampRange(1);
            obj.phases(1:numWavesToUse) = (obj.phaseRange(2) - obj.phaseRange(1)) * rand(1, numWavesToUse) + obj.phaseRange(1);
            
            % calculate an estimation of the SD based on amplitudes -
            % https://msp.ucsd.edu/syllabi/170.13f/course-notes/node2.html - Chpt2.4
            variances = obj.amplitudes(1:numWavesToUse).^2 / 2;
            total_variance = sum(variances);
            obj.sdCalc = sqrt(total_variance);
            return
        end

        function signal = generateSignal(obj, time, normalizeOutput)
            if nargin < 3 % default is true
                normalizeOutput = true;
            end
            % Generate the multisine signal.
            signal = zeros(size(time));
            
            % Determine the actual number of waves to use
            %numWavesToUse = min(obj.numWaves, obj.maxNumWaves);
            
            for i = 1:obj.numWaves
                signal = signal + obj.amplitudes(i) * sin(2 * pi * obj.frequencies(i) * time + obj.phases(i));
            end
            
            % Normalize the signal using min/max values
            if normalizeOutput && ~isempty(obj.sdCalc)
                signal = (signal) / (2*obj.sdCalc); % Center the signal around 0 by subtracting the mean and Normalize the signal based on standard deviation
            elseif normalizeOutput
                disp('Relevant values not found, initialize first');
            end
            
            % multiply gain
            signal = obj.gain*signal;
        end
    end
end
