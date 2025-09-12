function signal = GenerateMultisineNoise(time, reinitialize, phaseRange, freqRange, numWaves, ampRange, seed)
    % Use persistent variables to retain values across time-steps
    persistent generator;

    if isempty(generator)
        generator = MultisineNoise1D(seed);
        generator.phaseRange = phaseRange;
        generator.freqRange = freqRange;
        generator.numWaves = numWaves;
        generator.ampRange = ampRange;

        generator = generator.initWaves();
    end
    
    % Initialize the generator if it hasn't been already or if reinitialization is requested
    if reinitialize
        generator.phaseRange = phaseRange;
        generator.freqRange = freqRange;
        generator.numWaves = numWaves;
        generator.ampRange = ampRange;
        generator.seed = seed;

        generator = generator.initWaves();
    end

    % Generate the signal using the current time
    signal = generator.generateSignal(time);
end
