library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity lcd_driver is
    port (
        clk, reset : in std_logic;
        lcd_start  : in std_logic; -- Trigger transmission
        lcd_data_in: in std_logic_vector(7 downto 0); -- Data to write
        lcd_rs_in  : in std_logic; -- 0 for Command, 1 for Data
        lcd_done   : out std_logic; -- Handshake signal
        
        -- Physical pins connected to the board
        lcd_e, lcd_rs, lcd_rw : out std_logic;
        lcd_db : out std_logic_vector(7 downto 0)
    );
end lcd_driver;

architecture arch of lcd_driver is
    -- FSM States: Power-up delay, Initialization sequence, and Operation states
    type state_type is (power_up, init1, init2, init3, func_set, display_on, clear_disp, entry_mode, idle, send_en_high, send_en_low, wait_delay);
    signal state_reg, state_next : state_type;
    
    -- Timer counter (up to 50ms at 50MHz)
    signal count_reg, count_next : integer range 0 to 2500000 := 0; 
    
    -- Internal registers to hold output values
    signal data_bus_reg, data_bus_next : std_logic_vector(7 downto 0);
    signal rs_reg, rs_next : std_logic;
    
begin
    -- =================================================================
    -- Registers and Timer Process
    -- =================================================================
    process(clk, reset)
    begin
        if reset = '1' then
            state_reg <= power_up;
            count_reg <= 0;
            data_bus_reg <= (others => '0');
            rs_reg <= '0';
        elsif rising_edge(clk) then
            state_reg <= state_next;
            count_reg <= count_next;
            data_bus_reg <= data_bus_next;
            rs_reg <= rs_next;
        end if;
    end process;

    -- Physical Output Assignments
    lcd_rw <= '0'; -- Always Write mode
    lcd_db <= data_bus_reg;
    lcd_rs <= rs_reg;

    -- =================================================================
    -- Next State Logic
    -- =================================================================
    process(state_reg, count_reg, lcd_start, lcd_data_in, lcd_rs_in, data_bus_reg)
    begin
        -- Default assignments
        state_next <= state_reg;
        count_next <= count_reg;
        lcd_e <= '0';
        lcd_done <= '0';
        data_bus_next <= data_bus_reg;
        rs_next <= rs_reg;

        case state_reg is
            -- Wait 50ms after power-up (50MHz clock)
            when power_up =>
                if count_reg < 2500000 then 
                    count_next <= count_reg + 1;
                else
                    count_next <= 0;
                    state_next <= init1;
                end if;
                
            -- Initialization Sequence (HD44780 Datasheet)
            -- Function Set: 8-bit mode, 2 lines, 5x8 font (0x38)
            when init1 => 
                data_bus_next <= x"38"; rs_next <= '0'; 
                state_next <= send_en_high;
            
            -- Enable Pulse High (Min 230ns)
            when send_en_high =>
                lcd_e <= '1';
                if count_reg < 12 then -- ~240ns at 50MHz
                    count_next <= count_reg + 1;
                else
                    count_next <= 0;
                    state_next <= send_en_low;
                end if;

            -- Enable Pulse Low (Wait for execution time)
            when send_en_low =>
                lcd_e <= '0';
                if count_reg < 200000 then -- Wait ~4ms to be safe for all commands
                    count_next <= count_reg + 1;
                else
                    count_next <= 0;
                    -- State transition logic based on current command being executed
                    if data_bus_reg = x"38" then state_next <= display_on;
                    elsif data_bus_reg = x"0C" then state_next <= clear_disp;
                    elsif data_bus_reg = x"01" then state_next <= entry_mode;
                    elsif data_bus_reg = x"06" then state_next <= idle;
                    else state_next <= idle; -- Normal operation finished
                    end if;
                end if;

            -- Display ON/OFF Control: Display ON, Cursor OFF (0x0C)
            when display_on =>
                data_bus_next <= x"0C"; rs_next <= '0';
                state_next <= send_en_high;

            -- Clear Display (0x01)
            when clear_disp =>
                data_bus_next <= x"01"; rs_next <= '0';
                state_next <= send_en_high;

            -- Entry Mode Set: Increment cursor, No shift (0x06)
            when entry_mode =>
                data_bus_next <= x"06"; rs_next <= '0';
                state_next <= send_en_high;

            -- Idle: Waiting for commands from Top Level
            when idle =>
                lcd_done <= '1'; -- Signal ready
                if lcd_start = '1' then
                    data_bus_next <= lcd_data_in;
                    rs_next <= lcd_rs_in;
                    count_next <= 0;
                    state_next <= send_en_high;
                end if;
                
            when others => state_next <= idle;
        end case;
    end process;
end arch;