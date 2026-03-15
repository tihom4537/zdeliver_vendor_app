import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

class PaymentPage2 extends StatefulWidget {
  final double itemsTotal;
  final double discount;
  final double platformFee;
  final double deliveryCharge;
  final double grandTotal;
  final List<dynamic> items;

  const PaymentPage2({
    Key? key,
    required this.itemsTotal,
    required this.discount,
    required this.platformFee,
    required this.deliveryCharge,
    required this.grandTotal,
    required this.items,
  }) : super(key: key);

  @override
  State<PaymentPage2> createState() => _PaymentPage2State();
}

class _PaymentPage2State extends State<PaymentPage2> {
  bool isAcceptCashClicked = false;
  bool showBottomCard = false;
  bool isLoading = true;

  final storage = FlutterSecureStorage();

  // Variables to store API response data
  String customerId = '';
  String customerName = 'Loading...';
  String deliveryAddress = 'Loading...';

  @override
  void initState() {
    super.initState();
    fetchBookingDetails();
  }

  Future<void> createBilling() async {
    try {

      final bookingId = await storage.read(key: 'booking_id') ?? '';

      final vendorId = await storage.read(key: 'vendorId') ?? '';

      // Prepare the request body
      final requestBody = {
        'vendor_id': vendorId,
        'user_id': customerId,
        'booking_order_id': bookingId,
        'items': widget.items, // Using the items passed to the widget
        'total_price': widget.grandTotal,
        'payment_method': 'cash'
      };

      final response = await http.post(
        Uri.parse('http://10.0.2.2:8000/api/billing'), // Replace with your actual API URL
        headers: {
          'Content-Type': 'application/json',
          // Add any authentication headers if needed
          // 'Authorization': 'Bearer $token',
        },
        body: json.encode(requestBody),
      );

      if (response.statusCode == 201) {
        final data = json.decode(response.body);
        if (data['success'] == true) {
          // Show success message
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Payment accepted successfully!'),
              backgroundColor: Colors.green,
            ),
          );

          // You can navigate to next screen or update UI here
          // Navigator.pushReplacement(context, MaterialPageRoute(builder: (context) => NextPage()));
        } else {
          throw Exception(data['message'] ?? 'Failed to create billing');
        }
      } else {
        final errorData = json.decode(response.body);
        throw Exception(errorData['message'] ?? 'Failed to create billing');
      }
    } catch (error) {
      print('Error creating billing: $error');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: ${error.toString()}'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }


  Future<void> fetchBookingDetails() async {
    try {
      // Get booking_id from secure storage
      final bookingId = await storage.read(key: 'booking_id') ?? '';

      if (bookingId.isEmpty) {
        setState(() {
          customerName = 'No booking ID found';
          deliveryAddress = 'No booking ID found';
          isLoading = false;
        });
        return;
      }

      // Call the API
      final response = await http.get(
        Uri.parse('http://10.0.2.2:8000/api/v1/billing/bookings/$bookingId'), // Replace with your actual API URL
        headers: {
          'Content-Type': 'application/json',
          // Add any authentication headers if needed
          // 'Authorization': 'Bearer $token',
        },
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final bookings = data['bookings'];

        if (bookings != null && bookings.isNotEmpty) {
          final booking = bookings[0]; // Get first booking

          setState(() {
            customerId = booking['user_id']?.toString() ?? '';
            deliveryAddress = booking['address']?.toString() ?? 'Address not available';
            customerName = 'Customer ID: $customerId'; // You can modify this based on your needs
            isLoading = false;
          });
        } else {
          setState(() {
            customerName = 'No booking found';
            deliveryAddress = 'No booking found';
            isLoading = false;
          });
        }
      } else {
        setState(() {
          customerName = 'Error loading data';
          deliveryAddress = 'Error loading data';
          isLoading = false;
        });
      }
    } catch (error) {
      print('Error fetching booking details: $error');
      setState(() {
        customerName = 'Error: ${error.toString()}';
        deliveryAddress = 'Error: ${error.toString()}';
        isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: GestureDetector(
        onTap: () {
          if (showBottomCard) {
            setState(() {
              showBottomCard = false;
            });
          }
        },
        child: Stack(
          children: [
            SingleChildScrollView(
              child: SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Back button and title
                    Padding(
                      padding: const EdgeInsets.only(left: 6.0, top: 16.0, bottom: 0.0),
                      child: Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.arrow_back, size: 28),
                            onPressed: () {
                              Navigator.pop(context);
                            },
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                          ),
                        ],
                      ),
                    ),

                    // Payment title
                    Padding(
                      padding: EdgeInsets.only(left: 20.0, top: 0.0),
                      child: Text(
                        'Payment',
                        style: GoogleFonts.roboto(
                          fontSize: 20,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),

                    // Subtitle
                    Padding(
                      padding: EdgeInsets.only(left: 20.0, top: 2.0),
                      child: Text(
                        'wait for customer to make payment',
                        style: GoogleFonts.leagueSpartan(
                          fontSize: 19,
                          color: Colors.black87,
                        ),
                      ),
                    ),

                    // Light blue background starts here
                    Container(
                      margin: const EdgeInsets.only(top: 16.0),
                      decoration: const BoxDecoration(
                        color: Color(0xFFF0F8FF),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Payment status
                          Padding(
                            padding: EdgeInsets.all(16.0),
                            child: Text(
                              'Payment status : Incomplete',
                              style: GoogleFonts.leagueSpartan(
                                fontSize: 20,
                                color: Colors.red,
                                fontWeight: FontWeight.w600,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),

                          // Accept Cash button
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24.0),
                            child: ElevatedButton(
                              onPressed: ()  async {
                                setState(() {
                                  isAcceptCashClicked = !isAcceptCashClicked;
                                  showBottomCard = true;
                                });

                                if (customerId.isNotEmpty ) {
                                  await createBilling();
                                } else {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Customer data not loaded yet. Please wait.'),
                                      backgroundColor: Colors.orange,
                                    ),
                                  );
                                }
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: isAcceptCashClicked ? Color(0xFF328616): Colors.white,
                                foregroundColor: isAcceptCashClicked ? Colors.white : Colors.black87,
                                padding: const EdgeInsets.symmetric(vertical: 14.0),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8.0),
                                  side: const BorderSide(color: Colors.black54),
                                ),
                              ),
                              child:  Text(
                                'Accept Cash',
                                style: GoogleFonts.leagueSpartan(fontSize: 21,fontWeight: FontWeight.w600),
                              ),
                            ),
                          ),

                          // Customer details card
                          Container(
                            margin: const EdgeInsets.all(16.0),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(8.0),
                            ),
                            padding: const EdgeInsets.all(16.0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Customer name
                                const Text(
                                  'Customer name',
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: Colors.black54,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                isLoading
                                    ? const CircularProgressIndicator(strokeWidth: 2)
                                    : Text(
                                  customerName,
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 16),

                                // Delivery address
                                const Text(
                                  'Cart delivery address',
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: Colors.black54,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                isLoading
                                    ? const CircularProgressIndicator(strokeWidth: 2)
                                    : Text(
                                  deliveryAddress,
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 16),

                                // Date and Time
                                Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: const [
                                          Text(
                                            'Date',
                                            style: TextStyle(
                                              fontSize: 15,
                                              color: Colors.black54,
                                            ),
                                          ),
                                          SizedBox(height: 4),
                                          Text(
                                            '25/03/2025',
                                            style: TextStyle(
                                              fontSize: 17,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: const [
                                          Text(
                                            'Time',
                                            style: TextStyle(
                                              fontSize: 15,
                                              color: Colors.black54,
                                            ),
                                          ),
                                          SizedBox(height: 4),
                                          Text(
                                            '11:30 PM',
                                            style: TextStyle(
                                              fontSize: 17,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),

                          // Payment details card
                          Container(
                            margin: const EdgeInsets.symmetric(horizontal: 16.0),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(8.0),
                            ),
                            padding: const EdgeInsets.all(16.0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // To pay amount
                                Text(
                                  'To pay : Rs. ${widget.grandTotal.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 16),

                                // Bill Details
                                const Text(
                                  'Bill Details',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 12),

                                // Items Total
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text(
                                      'Items Total',
                                      style: TextStyle(fontSize: 16),
                                    ),
                                    Text(
                                      'Rs. ${widget.itemsTotal.toStringAsFixed(2)}',
                                      style: const TextStyle(fontSize: 16),
                                    ),
                                  ],
                                ),

                                // Dashed divider
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 8.0),
                                  child: CustomPaint(
                                    painter: DashedLinePainter(),
                                    size: Size(MediaQuery.of(context).size.width - 64, 1),
                                  ),
                                ),

                                // Display discount if applicable
                                if (widget.discount > 0) ...[
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      const Text(
                                        'Discount',
                                        style: TextStyle(fontSize: 16),
                                      ),
                                      Text(
                                        '- Rs. ${widget.discount.toStringAsFixed(2)}',
                                        style: const TextStyle(
                                          fontSize: 16,
                                          color: Colors.green,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 8.0),
                                    child: CustomPaint(
                                      painter: DashedLinePainter(),
                                      size: Size(MediaQuery.of(context).size.width - 64, 1),
                                    ),
                                  ),
                                ],

                                // Platform fee
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      children: const [
                                        Text(
                                          'Platform fee',
                                          style: TextStyle(fontSize: 16),
                                        ),
                                        SizedBox(width: 4),
                                        Icon(Icons.info_outline, size: 16, color: Colors.grey),
                                      ],
                                    ),
                                    Text(
                                      'Rs. ${widget.platformFee.toStringAsFixed(2)}',
                                      style: const TextStyle(fontSize: 16),
                                    ),
                                  ],
                                ),

                                // Dashed divider
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 8.0),
                                  child: CustomPaint(
                                    painter: DashedLinePainter(),
                                    size: Size(MediaQuery.of(context).size.width - 64, 1),
                                  ),
                                ),

                                // Delivery charge
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      children: const [
                                        Text(
                                          'Delivery charge',
                                          style: TextStyle(fontSize: 16),
                                        ),
                                        SizedBox(width: 4),
                                        Icon(Icons.info_outline, size: 16, color: Colors.grey),
                                      ],
                                    ),
                                    Text(
                                      'Rs. ${widget.deliveryCharge.toStringAsFixed(2)}',
                                      style: const TextStyle(fontSize: 16),
                                    ),
                                  ],
                                ),

                                // Dashed divider
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 8.0),
                                  child: CustomPaint(
                                    painter: DashedLinePainter(),
                                    size: Size(MediaQuery.of(context).size.width - 64, 1),
                                  ),
                                ),

                                // Grand Total
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text(
                                      'Grand Total',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    Text(
                                      'Rs. ${widget.grandTotal.toStringAsFixed(2)}',
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),

                          // Add some space at the bottom to ensure scrollability
                          const SizedBox(height: 32),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Bottom sliding card
            AnimatedPositioned(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeInOut,
              bottom: showBottomCard ? 0 : -150,
              left: 0,
              right: 0,
              child: GestureDetector(
                onTap: () {
                  // Prevent tap from propagating to the parent GestureDetector
                  // This prevents the card from disappearing when clicked on itself
                },
                child: Container(
                  height: 120,
                  padding: const EdgeInsets.symmetric(horizontal: 44),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(0),
                      topRight: Radius.circular(0),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.1),
                        spreadRadius: 1,
                        blurRadius: 10,
                        offset: const Offset(0, -4),
                      ),
                    ],
                  ),

                  child: Center(
                    child: SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () {
                          // Handle cash collected button press
                          setState(() {
                            showBottomCard = false;
                            // Update payment status or navigate to next screen here
                          });
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Color(0xFF3F2E78),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 18),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(22),
                          ),
                        ),
                        child: const Text(
                          'Cash collected',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Custom painter for dashed line
class DashedLinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    double dashWidth = 5, dashSpace = 3, startX = 0;
    final paint = Paint()
      ..color = Colors.grey.shade300
      ..strokeWidth = 1;

    while (startX < size.width) {
      canvas.drawLine(
        Offset(startX, 0),
        Offset(startX + dashWidth, 0),
        paint,
      );
      startX += dashWidth + dashSpace;
    }
  }

  @override
  bool shouldRepaint(CustomPainter oldDelegate) => false;
}