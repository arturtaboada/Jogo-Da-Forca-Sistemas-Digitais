library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity ps2_rx is
    port (
        clk, reset: in std_logic;
        ps2d, ps2c: in std_logic;  -- PS/2 Data and Clock lines
        rx_en: in std_logic;       -- Receive Enable
        rx_done_tick: out std_logic; -- Pulse when data is ready
        dout: out std_logic_vector(7 downto 0) -- 8-bit scan code
    );
end ps2_rx;

architecture arch of ps2_rx is
    type state_type is (idle, dps, load);
    signal state_reg, state_next: state_type;
    -- Filter signals for debouncing PS/2 clock
    signal filter_reg, filter_next: std_logic_vector(7 downto 0);
    signal f_ps2c_reg, f_ps2c_next: std_logic;
    
    signal n_reg, n_next: unsigned(3 downto 0); -- Bit counter
    signal b_reg, b_next: std_logic_vector(10 downto 0); -- Shift register
    signal fall_edge: std_logic; -- Falling edge detection
begin
    -- =================================================================
    -- Filter Process: Debouncing the PS/2 Clock
    -- =================================================================
    process (clk, reset)
    begin
        if reset = '1' then
            filter_reg <= (others => '0');
            f_ps2c_reg <= '0';
        elsif (clk'event and clk='1') then
            filter_reg <= filter_next;
            f_ps2c_reg <= f_ps2c_next;
        end if;
    end process;

    -- Shift in the new ps2c state
    filter_next <= ps2c & filter_reg(7 downto 1);
    
    -- Determine stable state: '1' if all 1s, '0' if all 0s
    f_ps2c_next <= '1' when filter_reg = "11111111" else
                   '0' when filter_reg = "00000000" else
                   f_ps2c_reg;
                   
    -- Detect falling edge (idle to active transition on PS/2 clock)
    fall_edge <= f_ps2c_reg and (not f_ps2c_next);

    -- =================================================================
    -- FSM and Data Registers
    -- =================================================================
    process (clk, reset)
    begin
        if reset = '1' then
            state_reg <= idle;
            n_reg <= (others => '0');
            b_reg <= (others => '0');
        elsif (clk'event and clk='1') then
            state_reg <= state_next;
            n_reg <= n_next;
            b_reg <= b_next;
        end if;
    end process;

    -- =================================================================
    -- Next State Logic
    -- =================================================================
    process (state_reg, n_reg, b_reg, fall_edge, rx_en, ps2d)
    begin
        rx_done_tick <= '0';
        state_next <= state_reg;
        n_next <= n_reg;
        b_next <= b_reg;
        
        case state_reg is
            when idle =>
                -- Wait for start bit (falling edge)
                if fall_edge = '1' and rx_en = '1' then
                    -- Shift in start bit
                    b_next <= ps2d & b_reg(10 downto 1);
                    n_next <= "1001"; -- Set bit counter
                    state_next <= dps;
                end if;
                
            when dps => -- Data/Parity/Stop bits
                if fall_edge = '1' then
                    b_next <= ps2d & b_reg(10 downto 1);
                    if n_reg = 0 then
                        state_next <= load;
                    else
                        n_next <= n_reg - 1;
                    end if;
                end if;
                
            when load =>
                -- 1 clock cycle to signal completion
                state_next <= idle;
                rx_done_tick <= '1';
        end case;
    end process;
    
    -- Output the 8 data bits (ignoring start, parity, and stop bits)
    dout <= b_reg(8 downto 1); 
end arch;